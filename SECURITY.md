# Security Policy

## Supported deployment target

Use the staging environment for development and validation. Do not point staging configuration at production databases or credentials.

## Reporting a vulnerability

Do not publish credentials, exploitable details, or personal data in public issues. Contact the repository owner privately through GitHub's repository security reporting features where available.

## Credential handling

- Never commit `.env` files, service-account JSON, private keys, signing secrets, database passwords, access tokens, or payment credentials.
- Store deployment secrets in the hosting provider's secret environment configuration or GitHub Actions secrets.
- Keep Supabase service-role credentials and Firebase Admin credentials on the server only.
- Rotate any credential that is accidentally exposed and remove it from active use; deleting a file from a later commit does not revoke the credential.
- Use least-privilege access and separate staging credentials from production credentials.

## Application security expectations

- Enforce authenticated ownership checks server-side for bookings, trips, messages, incidents, and fleet operations.
- Keep payment webhooks authenticated and idempotent.
- Verify ticket signatures and ticket status server-side.
- Keep wallet journals immutable and auditable.
- Do not rely on client-side role checks as authorization.
- Avoid logging passwords, tokens, payment secrets, or unnecessary passenger personal data.