#!/bin/bash
# EC2 user data for the web honeypot (honeypot-web).
# Runs once, as root, on first boot. Amazon Linux 2023, t3.micro, no key pair, IMDSv2 only.
# Serves a fake "Admin Portal" login page on ports 80 and 443 and logs every request as JSON.

# Install Docker and start it now and on every reboot.
dnf install -y docker
systemctl enable --now docker
# No real SSH: admin access is through SSM Session Manager.
systemctl disable --now sshd

# Folders for the web page, the TLS certificate and the logs.
mkdir -p /opt/webhoney/html /opt/webhoney/certs /var/log/webhoney
# Self-signed certificate so the site also answers on HTTPS (443).
# Bots scan 443 too; they don't care that the certificate isn't trusted.
openssl req -x509 -nodes -newkey rsa:2048 -days 365 -subj "/CN=admin-portal" -keyout /opt/webhoney/certs/key.pem -out /opt/webhoney/certs/cert.pem
# The bait: a plain login form that POSTs to /login.
cat > /opt/webhoney/html/index.html <<'EOF'
<!DOCTYPE html><html><head><title>Admin Portal - Sign In</title></head>
<body style="font-family:Arial;background:#f2f2f2">
<div style="width:320px;margin:120px auto;background:#fff;padding:24px;border-radius:8px">
<h2>Admin Portal</h2>
<form method="POST" action="/login">
<input name="username" placeholder="Username" style="width:100%;margin:6px 0;padding:8px"><br>
<input name="password" type="password" placeholder="Password" style="width:100%;margin:6px 0;padding:8px"><br>
<button type="submit" style="width:100%;padding:8px">Sign in</button>
</form></div></body></html>
EOF
# nginx config:
#  - log_format writes one JSON line per request: who (src_ip), what (method, uri),
#    which tool they claim to be (user_agent) and what they typed (body).
#  - every URL returns the login page, so scanners looking for /.env, /wp-login.php
#    etc. always "find something" and keep going.
#  - /login is passed to a tiny internal server so nginx records the POST body,
#    then always answers "Invalid username or password".
#  - server_tokens off hides the nginx version.
cat > /opt/webhoney/nginx.conf <<'EOF'
log_format honey escape=json '{"time":"$time_iso8601","src_ip":"$remote_addr","port":"$server_port","method":"$request_method","uri":"$request_uri","status":"$status","user_agent":"$http_user_agent","body":"$request_body"}';
server {
  listen 80 default_server;
  listen 443 ssl default_server;
  ssl_certificate /etc/nginx/certs/cert.pem;
  ssl_certificate_key /etc/nginx/certs/key.pem;
  server_tokens off;
  access_log /var/log/nginx/honey.json honey;
  root /usr/share/nginx/html;
  location = /login { proxy_pass http://127.0.0.1:8081; }
  location / { try_files $uri /index.html; }
}
server {
  listen 127.0.0.1:8081;
  access_log off;
  location / { default_type text/html; return 200 '<html><body style="font-family:Arial"><h3>Invalid username or password.</h3><a href="/">Try again</a></body></html>'; }
}
EOF
# Run nginx in a container with the page, config and certs mounted read-only.
# Logs land on the host in /var/log/webhoney/honey.json.
docker run -d --name webhoney --restart unless-stopped -p 80:80 -p 443:443 \
  -v /opt/webhoney/nginx.conf:/etc/nginx/conf.d/default.conf:ro \
  -v /opt/webhoney/html:/usr/share/nginx/html:ro \
  -v /opt/webhoney/certs:/etc/nginx/certs:ro \
  -v /var/log/webhoney:/var/log/nginx \
  nginx:stable-alpine
