# Supabase JWT validation

Configure these backend-only environment variables from the dedicated Ethio Bus
Supabase project:
- `SUPABASE_JWKS_URL`: project JWKS endpoint from Supabase Auth settings
- `SUPABASE_ISSUER`: exact issuer URL for the project Auth service
- `SUPABASE_AUDIENCE`: normally `authenticated`

The `/api/v1/system/me` route demonstrates signature, expiry, issuer and audience
validation. It does not implement business-role authorization. Add server-side
role and resource ownership checks to every protected business endpoint.

Do not authorize using `user_metadata`/`raw_user_meta_data`; those values are user
editable. Assign roles through trusted administrative operations and enforce
resource access in FastAPI and PostgreSQL RLS. Never put service-role credentials
in Flutter apps.

The JWKS client is cached for key reuse. Confirm the project's current signing
algorithm and issuer/JWKS URLs before deployment.
