# Reporting a security concern

Use a private channel for suspected unauthorized file access, exposure of credentials or private project data, or unexpected code execution. Ordinary crashes and design questions can follow [Support](SUPPORT.md).

## Send details privately

- On a GitHub repository offering private reporting, use **Security → Advisories → Report a vulnerability**. See [GitHub’s private reporting guide](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately).
- If that option is absent, use a verified private contact published by the maintainer or the private channel through which you received the build. If neither exists, request a private contact without disclosing the problem.
- Keep technical details, files and screenshots out of public issues, discussions and pull requests. Studio’s **Copy report** uses your clipboard. You decide where to share the copied text.

Include the Grove build, operating system, affected feature, observed impact and the smallest safe reproduction using data you own. State whether a local model, plugin, import or exported game was involved. Redact credentials, identifying details, private paths and customer data. Do not send a live secret, a complete project or someone else’s files.

If a secret may have been exposed, revoke or rotate it with the provider. Never share a browser authorization link, one-time code or session token in a report. Stop using the affected copy until you understand the risk. Test only in a disposable environment you control.

## While working with Grove

Treat unfamiliar Godot projects, editor plugins, scripts, dependencies and game executables as code. Review their origin before running them. Keep the optional [local model bridge](docs/MODELS.md) on loopback. Read the data-sharing notice in AI setup before connecting to a service. Review proposed edits before applying them. Back up work before importing an unfamiliar project or upgrading.
