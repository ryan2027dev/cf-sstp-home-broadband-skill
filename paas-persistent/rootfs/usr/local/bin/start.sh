#!/bin/sh
# Render entrypoint: env UUID/SUB_TOKEN, seed bootstrap, feed generation, exit verification.
mkdir -p /tmp/lists /etc/app/feed /etc/app/seeds
UUID_VAL="${UUID:-}"
[ -n "$UUID_VAL" ] || UUID_VAL=$(cat /proc/sys/kernel/random/uuid)
TOKEN_VAL="${SUB_TOKEN:-${TOKEN:-}}"
[ -n "$TOKEN_VAL" ] || TOKEN_VAL=$(python3 -c 'import secrets;print(secrets.token_hex(12))')
HOST_VAL="${RENDER_EXTERNAL_HOSTNAME:-${PUBLIC_HOST:-localhost}}"
PORT_VAL="${PORT:-8080}"
COUNTRIES_VAL="${COUNTRIES:-JP,KR,US,CA,VN,TH,MX,AR,AE,EC,HU,UA,RU}"
echo "starting host=$HOST_VAL port=$PORT_VAL countries=$COUNTRIES_VAL"
sed -i "s/<YOUR_UUID>/$UUID_VAL/g; s/YOUR_UUID/$UUID_VAL/g" /etc/app/core.yaml
sed -i "s/<YOUR_SUB_TOKEN>/$TOKEN_VAL/g; s/YOUR_SUB_TOKEN/$TOKEN_VAL/g; s/:8080/:$PORT_VAL/" /etc/app/edge.conf
python3 - <<'PYEOF'
import pathlib
p = pathlib.Path('/etc/app/core.yaml')
s = p.read_text()
ccs = ['JP','KR','US','CA','VN','TH','MX','AR','AE','EC','HU','UA','RU']
if 'socks-jp' not in s:
    listeners = ''.join(f"  - name: socks-{cc.lower()}\n    type: socks\n    port: {21001+i}\n    listen: 127.0.0.1\n    udp: false\n" for i, cc in enumerate(ccs))
    s = s.replace('proxy-providers:', listeners + 'proxy-providers:', 1)
    rules = ''.join(f"  - IN-NAME,socks-{cc.lower()},{cc}\n" for cc in ccs)
    s = s.replace('rules:\n', 'rules:\n' + rules, 1)
    p.write_text(s)
PYEOF
if ! ls /etc/app/seeds/*.yaml >/dev/null 2>&1; then
  echo 'building seeds from public pool...'
  timeout 120 python3 /usr/local/bin/build_seeds.py --countries "$COUNTRIES_VAL" --max-per-country 4 --out /etc/app/seeds || echo 'seed build failed, continuing'
fi
for cc in $(echo "$COUNTRIES_VAL" | tr ',' ' '); do
  lc=$(echo "$cc" | tr 'A-Z' 'a-z')
  [ -f "/etc/app/seeds/$lc.yaml" ] || printf 'proxies: []\n' > "/etc/app/seeds/$lc.yaml"
done
python3 /usr/local/bin/make_feed.py --host "$HOST_VAL" --uuid "$UUID_VAL" --countries "$COUNTRIES_VAL" --out /etc/app/feed/sub.txt || echo 'feed generation failed'
for f in /etc/app/seeds/*.yaml; do
  b=$(basename "$f")
  [ -f "/tmp/lists/$b" ] || cp "$f" "/tmp/lists/$b"
done
cat > /tmp/verify.py <<'PYEOF'
import subprocess, json, time, datetime
CCS = ['JP','KR','US','CA','VN','TH','MX','AR','AE','EC','HU','UA','RU']
for attempt in range(3):
    out = {'checked_at': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'attempt': attempt + 1, 'results': {}}
    for i, cc in enumerate(CCS):
        port = 21001 + i
        rec = {'ok': False}
        for url in ['https://ipapi.co/json/', 'https://ipwho.is/']:
            try:
                r = subprocess.run(['curl','-s','--max-time','35','--socks5-hostname',f'127.0.0.1:{port}',url], capture_output=True, text=True, timeout=40)
                d = json.loads(r.stdout)
                code = d.get('country_code')
                ip = d.get('ip')
                if ip:
                    org = d.get('org') or ((d.get('connection') or {}).get('isp'))
                    rec = {'ok': code == cc, 'exit_country': code, 'ip': ip, 'org': org, 'city': d.get('city')}
                    break
            except Exception as e:
                rec = {'ok': False, 'error': str(e)[:140]}
        out['results'][cc] = rec
        print('verify', cc, rec, flush=True)
        open('/etc/app/feed/verify.json','w').write(json.dumps(out, indent=2))
    time.sleep(180)
PYEOF
GOMEMLIMIT=280MiB /usr/local/bin/core -d /tmp -f /etc/app/core.yaml &
GOMEMLIMIT=48MiB /usr/local/bin/refresh &
(sleep 35; python3 /tmp/verify.py) &
exec env GOMEMLIMIT=64MiB /usr/local/bin/edge run --config /etc/app/edge.conf --adapter caddyfile
