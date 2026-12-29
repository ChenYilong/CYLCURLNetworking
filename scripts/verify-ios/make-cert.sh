#!/bin/bash
# Writes ca.pem, leaf.pem, leaf.key and expired.pem (a throwaway test root and server certificates) to the current folder.
set -euo pipefail
export MSYS2_ARG_CONV_EXCL=/CN= # Git Bash on Windows would rewrite -subj "/CN=..." into a path
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=${CYL_ROOT_CN:-CYL verify root}" -keyout ca.key -out ca.pem \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=api.cyl.test" -keyout leaf.key -out leaf.csr 2>/dev/null
printf 'subjectAltName=DNS:api.cyl.test,DNS:proxy.cyl.test,DNS:nomap.cyl.test,DNS:localhost,IP:10.0.2.2,IP:127.0.0.1\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > leaf.ext
openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 30 -extfile leaf.ext -out leaf.pem 2>/dev/null
# expired.pem: the same key and names, not valid since 2020. `openssl ca` takes both dates, in LibreSSL too.
printf '[ca]\ndefault_ca=cyl\n[cyl]\ndatabase=index.txt\nnew_certs_dir=.\nserial=serial\ndefault_md=sha256\npolicy=any\n[any]\ncommonName=supplied\n' > expired.cnf
: > index.txt
echo 1000 > serial
openssl ca -config expired.cnf -batch -notext -startdate 200101000000Z -enddate 200102000000Z -cert ca.pem -keyfile ca.key \
  -extfile leaf.ext -in leaf.csr -out expired.pem 2>/dev/null
