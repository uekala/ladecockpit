# External invoice import (Electra / IMAP)

The optional mail importer checks an IMAP mailbox for unread PDF attachments and currently parses Electra SAS German/English invoices. It stores original PDFs under `/data/invoices/mail` and extracted accounting fields in the `mail_invoices` SQLite table. Invoice number and SHA-256 are unique to prevent duplicates.

Configure the optional IMAP settings in the Home Assistant app options or environment:
- `MAIL_IMAP_HOST`, `MAIL_IMAP_USER`, `MAIL_IMAP_PASSWORD`
- `MAIL_IMAP_PORT` (default 993), `MAIL_IMAP_FOLDER` (default INBOX)
- `MAIL_IMAP_FROM` (optional sender filter, e.g. go-electra.com)
- `MAIL_POLL_MINUTES` (default 15)

Use an app-specific mailbox password where supported. The importer only reads the configured folder and marks messages as read after at least one supported invoice PDF was processed. Unsupported attachments remain unprocessed.
