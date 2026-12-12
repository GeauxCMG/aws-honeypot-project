#!/bin/bash
# EC2 user data for the SSH/Telnet honeypot (honeypot-ssh).
# Runs once, as root, the first time the instance boots.
# OS: Amazon Linux 2023, t3.micro, no key pair, IMDSv2 only.

# Install Docker and start it now and on every reboot.
dnf install -y docker
systemctl enable --now docker

# Turn OFF the real SSH server. Port 22 now belongs to the bait only.
# Admin access is through AWS Systems Manager Session Manager instead,
# so there is no real login port and no SSH key to steal.
systemctl disable --now sshd

# Run Cowrie, a medium-interaction SSH/Telnet honeypot, in a container.
#   -p 22:2222 / -p 23:2223  public SSH and Telnet ports -> Cowrie's ports
#   COWRIE_TELNET_ENABLED     also listen for Telnet (IoT botnets love it)
#   -v cowrie-var:...         keep logs and captured files in a Docker volume
#   --restart unless-stopped  come back automatically after a crash or reboot
docker run -d --name cowrie --restart unless-stopped \
  -p 22:2222 -p 23:2223 \
  -e COWRIE_TELNET_ENABLED=yes \
  -v cowrie-var:/cowrie/cowrie-git/var \
  cowrie/cowrie:latest
