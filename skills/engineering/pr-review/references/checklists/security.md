# Security checklist

Prompts for what to look for, not findings. Follow what an outsider controls from where it enters to where it does harm; the traced path decides, not the pattern's name.

| Look for | It is a finding when |
|---|---|
| Injection: SQL, shell, HTML, templates | outside input reaches the query, command or page unescaped |
| Access bypass | a new endpoint has no authentication, user A can reach user B's record by its id, a role gains an action, or a state change accepts a forged cross-site request |
| Secrets | a key, token, password or personal data lands in source, a log, an error message or a URL |
| Unsafe loading | outside data goes into something that can build objects or run code, such as pickle |
| Server-side requests and file paths | an outsider picks the URL the server calls, or a path that can leave its folder |
| Cryptography | passwords use a fast hash, a key or IV is fixed in source, or certificate checks are off in production |
| Feature gates | an internal or unreleased feature becomes reachable: a default turned on, or one call path without the guard its siblings have |
| Protections turned off | this diff opens CORS with credentials, enables debug mode or removes security middleware on a production path |

Not findings: a second layer on input that is already safe, general hardening advice, dev and test settings, and attacks that need access to the machine.

Adapted from the security reviewer in [compound-engineering](https://github.com/EveryInc/compound-engineering-plugin) 3.29.0, MIT, © 2025 Every. A copy, so an update there can't change our reviews.
