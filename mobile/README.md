# JalLink app

Flutter, Android only. Customers, delivery partners and team members use the same app.

- `lib/core/` design (theme, shared widgets), map, links, formatting, and the language layer
  (`i18n.dart`, Gujarati text in `gu.dart`).
- `lib/data/` server client, sign-in session, payments and phone notifications.
- `lib/features/` the screens: `start/` (opening and sign-in), `customer/`, `partner/`.

The server address comes from `api_url.txt` at build time (`--dart-define=API_URL=...`).

## Adding or changing text
Write the English in the screen as usual. For Gujarati, add the same English line with its
Gujarati to `lib/core/gu.dart`. Values that change go in as `{}` (for example
`'{} bottles left': '{} બોટલ બાકી'`); use `{0}`, `{1}` when the Gujarati order differs.
Lines that are missing from `gu.dart` simply show in English.
