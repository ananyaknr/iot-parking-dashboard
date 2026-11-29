#pragma once
#include <WiFiUdp.h>
#include <psa/crypto.h>
#include <Preferences.h>

// Unicast works without mDNS/multicast forwarding. Only the network task calls this.
// HMAC uses the existing private MQTT secret; no credentials appear in datagrams.
inline String discoveryMac(const String &body) {
  unsigned char digest[32]; char hex[65]; size_t length=0;
  psa_key_attributes_t attributes=PSA_KEY_ATTRIBUTES_INIT;
  psa_set_key_usage_flags(&attributes,PSA_KEY_USAGE_SIGN_MESSAGE);
  psa_set_key_algorithm(&attributes,PSA_ALG_HMAC(PSA_ALG_SHA_256));
  psa_set_key_type(&attributes,PSA_KEY_TYPE_HMAC);
  mbedtls_svc_key_id_t key=0;
  if(psa_crypto_init()!=PSA_SUCCESS || psa_import_key(&attributes,
      reinterpret_cast<const uint8_t*>(MQTT_PASSWORD),strlen(MQTT_PASSWORD),&key)!=PSA_SUCCESS) return "";
  psa_status_t status=psa_mac_compute(key,PSA_ALG_HMAC(PSA_ALG_SHA_256),
      reinterpret_cast<const uint8_t*>(body.c_str()),body.length(),digest,sizeof(digest),&length);
  psa_destroy_key(key);
  if(status!=PSA_SUCCESS || length!=32) return "";
  for(unsigned i=0;i<32;i++) snprintf(hex+i*2,3,"%02x",digest[i]);
  return String(hex);
}

inline bool discoverBroker(IPAddress &broker) {
  uint32_t ip=0, mask=0;
  for(unsigned i=0;i<4;i++){ip=(ip<<8)|WiFi.localIP()[i];mask=(mask<<8)|WiFi.subnetMask()[i];}
  uint32_t count=~mask;
  if(count>1023 || count<3) return false;
  WiFiUDP udp;
  if(!udp.begin(0)) return false;
  char random[17]; snprintf(random,sizeof(random),"%08lx%08lx",(unsigned long)esp_random(),(unsigned long)esp_random());
  String nonce(random), request="PARKING_DISCOVER|"+nonce;
  String signature=discoveryMac(request);
  if(signature.length()!=64){udp.stop();return false;}
  request+="|"+signature;
  uint32_t network=ip&mask;
  for(uint32_t n=1;n<count;n++) {
    uint32_t candidate=network+n;
    if(candidate==ip) continue;
    IPAddress target(candidate>>24,(candidate>>16)&255,(candidate>>8)&255,candidate&255);
    udp.beginPacket(target,1884); udp.write(reinterpret_cast<const uint8_t*>(request.c_str()),request.length()); udp.endPacket();
    vTaskDelay(pdMS_TO_TICKS(2));
  }
  uint32_t until=millis()+1000;
  bool found=false;
  while(static_cast<int32_t>(until-millis())>0) {
    if(udp.parsePacket()) {
      char buffer[220]; int size=udp.read(buffer,sizeof(buffer)-1); if(size<=0) continue;buffer[size]=0;
      String response(buffer); int split=response.lastIndexOf('|');
      if(split<0) continue;
      String body=response.substring(0,split);
      String expected="PARKING_BROKER|"+nonce+"|"+udp.remoteIP().toString()+"|1883";
      if(body!=expected || response.substring(split+1)!=discoveryMac(body)) continue;
      if(found && broker!=udp.remoteIP()){udp.stop();return false;} // ambiguous broker
      broker=udp.remoteIP();found=true;
    }
    vTaskDelay(pdMS_TO_TICKS(10));
  }
  udp.stop();return found;
}
