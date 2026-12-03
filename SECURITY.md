# Security policy

16x Sight is meant to watch what software does on a Mac, and parts of it will run with system privileges. A security problem in it matters, and we want to hear about it privately.

## Supported versions

There is no release yet. The project is at the planning stage, and the first code is being written. Reports about anything in this repository are welcome: code, scripts, workflows, data files, and the design where it has a security consequence.

## How to report

Report privately through GitHub's private vulnerability reporting:

1. Open the repository's **Security** tab.
2. Choose **Report a vulnerability**.

The form is also at <https://github.com/engrmnaveed/macSight16x/security/advisories/new>.

Please do not report a vulnerability in a public issue, a pull request or a discussion. You will never be asked to open a public issue for a security problem.

There is no security e-mail address at the moment. Private vulnerability reporting needs a GitHub account.

## What to include

- What is affected: the file, component, commit or version.
- What an attacker could do, and what they would need first (for example, code already running as the logged-in user).
- Steps to reproduce, or a proof of concept.
- Whether you have told anyone else.

Logs and screenshots can contain user names, project names, host names and tokens. Remove anything private before you send them.

## What to expect

- A first response within three working days.
- A fix, or a plan for one, within thirty days.
- Coordinated disclosure: we agree with you when the details are published.
- Credit in the advisory, under the name you choose, if you want it.
- A published security advisory for anything that affected a release.
- There is no bug bounty.

## Known limits

Sight is designed to make misuse of access hard to do unnoticed and easy to stop. It cannot make misuse impossible. The limits are listed in section 3 of [docs/engineering/security-privacy.md](docs/engineering/security-privacy.md). For example, a program can send data to a destination it is already allowed to reach, or act through another program that has its own access.

Those documented limits are not vulnerabilities. A way around Sight that is not in that list is, and we want to hear about it.

Also out of scope: an attacker who already has root or physical access to an unlocked Mac, and kernel-level compromise.
