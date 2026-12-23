#!/bin/bash
# Writes ca.pem, leaf.pem and leaf.key (a throwaway test root and server certificate) to the current folder.
set -euo pipefail
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=${CYL_ROOT_CN:-CYL verify root}" -keyout ca.key -out ca.pem \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=api.cyl.test" -keyout leaf.key -out leaf.csr 2>/dev/null
printf 'subjectAltName=DNS:api.cyl.test,DNS:proxy.cyl.test,DNS:nomap.cyl.test,DNS:localhost,IP:10.0.2.2,IP:127.0.0.1\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > leaf.ext
openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -extfile leaf.ext -out leaf.pem 2>/dev/null
