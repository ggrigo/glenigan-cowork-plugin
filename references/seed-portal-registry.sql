-- ============================================================
-- Seed: Portal Registry
-- 17 known Idox portals. Verified + untested.
-- Source: manual mapping from Glenigan planning authorities.
-- Run: loaded by /glenigan-init after CREATE TABLE statements.
-- ============================================================

INSERT OR IGNORE INTO portal_registry (authority_name, portal_url, portal_type, csrf_required, connectivity, notes) VALUES
    ('Bristol', 'https://pa.bristol.gov.uk/online-applications', 'idox', 1, 'connected', 'CSRF required. Docs often paginated.'),
    ('Southwark', 'https://planning.southwark.gov.uk/online-applications', 'idox', 0, 'connected', 'Documents often paginated.'),
    ('Oxford', 'https://public.oxford.gov.uk/online-applications', 'idox', 0, 'connected', 'Lazy-loaded doc tables — add 2s wait.'),
    ('Barnet', 'https://publicaccess.barnet.gov.uk/online-applications', 'idox', 0, 'connected', 'Standard Idox.'),
    ('Solihull', 'https://publicaccess.solihull.gov.uk/online-applications', 'idox', 0, 'connected', 'Standard Idox.'),
    ('Sefton', 'https://pa.sefton.gov.uk/online-applications', 'idox', 0, 'connected', 'Standard Idox.'),
    ('Westminster', 'https://idoxpa.westminster.gov.uk/online-applications', 'idox', 0, 'connected', 'Aggressive rate limiting — use 3-5s delays.'),
    ('Wolverhampton', 'https://planningonline.wolverhampton.gov.uk/online-applications', 'idox', 0, 'connected', 'Standard Idox.'),
    ('Brighton & Hove', 'https://planningapps.brighton-hove.gov.uk/online-applications', 'idox', 0, 'untested', 'Uses searchCriteria.do pattern.'),
    ('Cornwall', 'https://planning.cornwall.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Gloucestershire', 'https://planning.gloucestershire.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Medway', 'https://publicaccess.medway.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Tower Hamlets', 'https://development.towerhamlets.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Southampton', 'https://planningpublicaccess.southampton.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Leeds', 'https://publicaccess.leeds.gov.uk/online-applications', 'idox', 0, 'untested', 'Standard Idox.'),
    ('Swindon', 'https://pa.swindon.gov.uk/publicaccess', 'idox', 0, 'untested', 'PublicAccess variant. Uses S/ prefix in refs.'),
    ('Cardiff', 'https://www.cardiffidoxcloud.wales/publicaccess', 'idox', 0, 'untested', 'Welsh authority, .wales domain.');
