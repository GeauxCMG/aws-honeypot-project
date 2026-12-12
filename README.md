# AWS Honeypot: Catching Real Attackers in the Cloud
I'm building two honeypots in AWS (a fake SSH server and a fake website) to capture real attackers, map them live, auto-block the worst ones, and turn the findings into a NIST/CIS risk report.

Skills: Cloud security, SOC analysis, IAM least privilege, GRC
Status: Phase 2 of 9 complete. Both honeypots are live and collecting attacks.

## Architecture (so far)

```
                    Internet (bots and attackers)
                     |                        |
          SSH 22 / Telnet 23            HTTP 80 / HTTPS 443
                     |                        |
  +------------------|------------------------|-------------------+
  | VPC honeypot  10.0.0.0/16  (us-east-2, no NAT, no private)    |
  |                  |                        |                   |
  |  public subnet us-east-2a       public subnet us-east-2b      |
  |  +--------------------------+   +--------------------------+  |
  |  | honeypot-ssh (t3.micro)  |   | honeypot-web (t3.micro)  |  |
  |  | Cowrie in Docker         |   | nginx fake login page    |  |
  |  | SG: in 22,23 / out 443   |   | SG: in 80,443 / out 443  |  |
  |  +--------------------------+   +--------------------------+  |
  |        admin access for both: SSM Session Manager only        |
  +---------------------------------------------------------------+
```

## Progress

- [x] **Phase 1 - Account and guardrails:** dedicated AWS account, MFA, zero-spend and monthly budget alerts, AWS CLI
- [x] **Phase 2 - Network and two honeypots** (details below)
- [ ] Phase 3 - Logging: CloudWatch, CloudTrail, VPC Flow Logs
- [ ] Phase 4 - Live attack map
- [ ] Phase 5 - Automated response: Lambda auto-blocks malware downloaders in the network ACL
- [ ] Phase 6 - Least-privilege IAM review
- [ ] Phase 7 - Collect for 3-4 weeks and investigate (Athena, MITRE ATT&CK, VirusTotal, AbuseIPDB)
- [ ] Phase 8 - Risk report mapped to NIST CSF 2.0 and CIS Controls v8
- [ ] Phase 9 - Showcase site, videos, teardown

## Phase 2: Network and two honeypots

| Step | What I built | Why |
|---|---|---|
| VPC | `10.0.0.0/16`, two public subnets in different Availability Zones, no NAT gateway | Keeps the honeypots isolated from everything else. No private subnets means no NAT needed (saves ~$32/month). |
| Security groups | One per server. SSH honeypot: inbound 22 and 23. Web honeypot: inbound 80 and 443. Outbound: HTTPS 443 only for both. | Network least privilege: each server opens only the ports its bait needs. Locking outbound to 443 stops a compromised honeypot from being used to attack other systems, while still letting it reach AWS services. |
| IAM role | `honeypot-ec2-role` with `AmazonSSMManagedInstanceCore` and `CloudWatchAgentServerPolicy` | Lets me manage the servers through Session Manager (no real SSH port, no keys) and lets them ship logs. Temporary credentials only. Will be tightened in Phase 6. |
| SSH honeypot | [Cowrie](https://github.com/cowrie/cowrie) in Docker. Real `sshd` disabled. IMDSv2 required. | Attackers get a convincing fake Debian shell and every login, password and command is logged. IMDSv2 protects the role's credentials (the 2019 Capital One breach abused IMDSv1). |
| Web honeypot | nginx in Docker serving a fake "Admin Portal" login on HTTP and HTTPS | Catches web scanners (`/.env`, `/wp-login.php`) and password guessing. Every request, including what was typed into the form, is logged as one JSON line. |
| Testing | Logged in to Cowrie as an "attacker" and submitted fake credentials to the web login | Confirmed both honeypots log what they should before collecting real data. |

The setup scripts are in [`scripts/`](scripts/), with comments on every step:
- [`ssh-honeypot-userdata.sh`](scripts/ssh-honeypot-userdata.sh)
- [`web-honeypot-userdata.sh`](scripts/web-honeypot-userdata.sh)

**Accepted risk (for the Phase 8 report):** AWS flags port 22 as open to the whole internet. That's intentional because it's the bait, and the real SSH server is turned off.
