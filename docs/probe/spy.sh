#!/bin/sh
echo "ARGS $*" >> /w/calls.log
prev=; log=
for a in "$@"; do
  [ "$prev" = --bundle ] && cp "$a/config.json" "/w/config-$(date +%s%N).json"
  [ "$prev" = --log ] && log=$a
  prev=$a
done
/usr/bin/runc "$@" 2>/w/stderr; c=$?
cat /w/stderr >&2
sed 's/^/  stderr /' /w/stderr >> /w/calls.log
[ -f "$log" ] && sed 's/^/  log /' "$log" >> /w/calls.log
echo "  -> $c" >> /w/calls.log
exit $c
