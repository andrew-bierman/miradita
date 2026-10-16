# Security

Report credential exposure or vulnerabilities privately to the repository owner through an already established channel. A dedicated security contact has not yet been published; do not invent one or post exploit details in an issue while waiting for a private route.

Share a sanitized description of the affected revision, request stage and impact. Never attach passwords, tokens, account exports, private URLs, raw authenticated responses, accessibility dumps or unsanitized XCTest bundles. If credentials were exposed, coordinate revocation with the account owner rather than silently changing them.

HTTPS uses normal certificate validation. Self-hosted HTTP is supported but is unencrypted; choose it only with awareness of the network context. Do not bypass trust validation or extract browser sessions to make tests pass. Local test credentials, app sessions and a public reviewer sandbox are separate scopes.

Session lifecycle, transport, response redaction and configuration recovery remain under release acceptance. Passing CI is not production security certification. See [testing boundaries](docs/testing.md) and [third-party notices](THIRD_PARTY_NOTICES.md).
