"""Focused discovery checks; synthetic identities and local UDP only."""
import hashlib
import hmac
import socket
import threading
import unittest
from demo_network import hosts, select_cameras, serve, validate_network


class DiscoveryTests(unittest.TestCase):
    def test_changed_subnets(self):
        for address, prefix, expected in [('172.20.10.12', 28, 13), ('192.168.43.9', 24, 253)]:
            network, peers = hosts(address, prefix)
            self.assertEqual(len(peers), expected)
            self.assertNotIn(address, peers)
            self.assertTrue(all(socket.inet_aton(ip) for ip in peers))
        with self.assertRaises(ValueError):
            hosts('10.1.2.3', 16)

    def test_roles_and_missing(self):
        cameras = [{'role': 'entrance', 'mac': '00:11:22:33:44:55'},
                   {'role': 'exit', 'mac': '00:11:22:33:44:66'}]
        self.assertEqual(set(select_cameras(cameras)), {'entrance', 'exit'})
        for invalid in ([], cameras[:1], cameras + cameras[:1],
                        [cameras[0], {**cameras[1], 'mac': cameras[0]['mac']}],
                        [{**cameras[0], 'role': 'unknown'}, cameras[1]]):
            with self.assertRaises(ValueError):
                select_cameras(invalid)

    def test_wrong_network(self):
        for actual, address in [('other-hotspot', '192.168.1.8'), ('demo', '169.254.1.8')]:
            with self.assertRaises(ValueError):
                validate_network('demo', actual, address, 24)
        validate_network('demo', 'demo', '192.168.43.9', 24)

    def test_authenticated_unicast(self):
        threading.Thread(target=serve, args=('127.0.0.1', 30, 'fixture-secret'), daemon=True).start()
        nonce='0123456789abcdef'
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
            client.settimeout(1)
            body=f'PARKING_DISCOVER|{nonce}'
            signature=hmac.new(b'fixture-secret',body.encode(),hashlib.sha256).hexdigest()
            # Retry allows the responder thread to bind without a fixed sleep.
            for _ in range(3):
                client.sendto(f'{body}|{signature}'.encode(),('127.0.0.1',1884))
                try:
                    response,_=client.recvfrom(256)
                    break
                except socket.timeout:
                    continue
            else:
                self.fail('No discovery reply')
            reply,tag=response.decode().rsplit('|',1)
            self.assertEqual(reply,f'PARKING_BROKER|{nonce}|127.0.0.1|1883')
            self.assertEqual(tag,hmac.new(b'fixture-secret',reply.encode(),hashlib.sha256).hexdigest())
            client.sendto(f'{body}|invalid'.encode(),('127.0.0.1',1884))
            with self.assertRaises(socket.timeout):
                client.recvfrom(256)


if __name__ == '__main__':
    unittest.main()
