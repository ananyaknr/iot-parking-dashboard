"""Bounded camera discovery and authenticated unicast broker discovery. No writes to parking."""
import argparse
import concurrent.futures
import hashlib
import hmac
import ipaddress
import json
import re
import socket
from pathlib import Path

import httpx
from dotenv import dotenv_values

DISCOVERY_PORT = 1884


def validate_network(expected, actual, address, prefix):
    if not expected or actual != expected:
        raise ValueError('Wrong network: connect to the configured demonstration hotspot')
    ip = ipaddress.ip_address(address)
    if ip.is_loopback or ip.is_link_local or ip.is_unspecified or ip.is_multicast:
        raise ValueError('Invalid demonstration interface address')
    return hosts(address, prefix)


def hosts(address, prefix):
    network = ipaddress.ip_network(f'{address}/{prefix}', strict=False)
    if network.num_addresses > 1024:
        raise ValueError('Demo subnet exceeds 1024 addresses; use a dedicated smaller hotspot')
    return network, [str(ip) for ip in network.hosts() if str(ip) != address]


def select_cameras(found):
    result, macs = {}, set()
    for device in found:
        role, mac = device.get('role'), device.get('mac', '').upper()
        if role not in ('entrance', 'exit'):
            raise ValueError('Camera has unknown role')
        if role in result or (mac and mac in macs):
            raise ValueError('Duplicate camera role or MAC; refusing ambiguous cameras')
        if mac and not re.fullmatch(r'(?:[0-9A-F]{2}:){5}[0-9A-F]{2}', mac):
            raise ValueError('Invalid camera MAC')
        result[role] = device
        if mac:
            macs.add(mac)
    if set(result) != {'entrance', 'exit'}:
        missing = ', '.join(sorted({'entrance', 'exit'} - set(result)))
        raise ValueError(f'Both entrance and exit cameras must be reachable; missing: {missing}')
    return result


def discover(address, prefix):
    _, candidates = hosts(address, prefix)
    def probe(ip):
        try:
            with httpx.Client(trust_env=False, timeout=1.5, follow_redirects=False) as client:
                response = client.get(f'http://{ip}/health')
                response.raise_for_status()
                data = response.json()
                if data.get('camera') != 'ready' or data.get('status') != 'ok':
                    return None
                return {**data, 'url': f'http://{ip}/capture'}
        except (httpx.HTTPError, ValueError):
            return None
    with concurrent.futures.ThreadPoolExecutor(max_workers=32) as pool:
        found = [item for item in pool.map(probe, candidates) if item]
    cameras = select_cameras(found)
    for role, camera in cameras.items():
        with httpx.Client(trust_env=False, timeout=8, follow_redirects=False) as client:
            response = client.get(camera['url'], headers={'Cache-Control': 'no-cache'})
            response.raise_for_status()
            from PIL import Image
            from io import BytesIO
            if not response.headers.get('content-type', '').startswith('image/jpeg'):
                raise ValueError(f'{role} capture is not JPEG')
            with Image.open(BytesIO(response.content)) as image:
                if image.format != 'JPEG':
                    raise ValueError(f'{role} capture invalid')
                image.load()
            camera['jpeg_bytes'] = len(response.content)
    return cameras


def serve(address, prefix, secret):
    network, _ = hosts(address, prefix)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind((address, DISCOVERY_PORT))
        while True:
            request, peer = sock.recvfrom(256)
            if ipaddress.ip_address(peer[0]) not in network:
                continue
            try:
                kind, nonce, signature = request.decode('ascii').split('|')
                if kind != 'PARKING_DISCOVER' or not re.fullmatch('[0-9a-f]{16}', nonce):
                    continue
                expected = hmac.new(secret.encode(), f'{kind}|{nonce}'.encode(), hashlib.sha256).hexdigest()
                if not hmac.compare_digest(signature, expected):
                    continue
                body = f'PARKING_BROKER|{nonce}|{address}|1883'
                signature = hmac.new(secret.encode(), body.encode(), hashlib.sha256).hexdigest()
                sock.sendto(f'{body}|{signature}'.encode(), peer)
            except (ValueError, UnicodeError):
                continue


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['cameras', 'serve', 'network'])
    parser.add_argument('--address', required=True)
    parser.add_argument('--prefix', required=True, type=int)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--expected-ssid')
    parser.add_argument('--actual-ssid')
    args = parser.parse_args()
    if args.action == 'network':
        validate_network(args.expected_ssid, args.actual_ssid, args.address, args.prefix)
    elif args.action == 'serve':
        values = dotenv_values(Path(__file__).resolve().parents[1] / '.env')
        serve(args.address, args.prefix, values['MQTT_PASSWORD'])
    else:
        cameras = discover(args.address, args.prefix)
        args.output.write_text(json.dumps(cameras, indent=2), encoding='utf-8')
        for role, camera in cameras.items():
            print(f'PASS camera {role}: {camera.get("mac", "MAC unavailable")} {camera["url"]} JPEG {camera["jpeg_bytes"]} bytes')
