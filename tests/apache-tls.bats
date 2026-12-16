#!/usr/bin/env bats

setup() {
  REPOSITORY_ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
  CIPHER_SUITE="$(awk '$1 == "SSLCipherSuite" { print $2 }' "$REPOSITORY_ROOT/apache/vhost-ssl.conf")"
  [ -n "$CIPHER_SUITE" ]
}

# "!RSA" only excludes RSA key exchange. Without "!SHA1" the list still offers
# CBC suites with a SHA-1 MAC to TLS 1.2 clients, such as ECDHE-RSA-AES256-SHA.
@test "Apache offers no cipher suite with a SHA-1 MAC" {
  run openssl ciphers -v "$CIPHER_SUITE"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Mac=SHA1"* ]]
}

@test "Apache still offers AES-GCM suites to TLS 1.2 clients" {
  run openssl ciphers -v "$CIPHER_SUITE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"ECDHE-RSA-AES256-GCM-SHA384"* ]]
  [[ "$output" == *"ECDHE-RSA-AES128-GCM-SHA256"* ]]
}
