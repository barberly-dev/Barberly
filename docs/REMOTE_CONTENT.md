# BARBERLY remote content

BARBERLY Barber and Customer display a small optional content card configured by
`remote-content.json` at the repository root.

## What can be changed without an APK build

Edit the matching audience section:

- `barbers`: content shown in the barber queue dashboard.
- `customers`: content shown on the customer's shop screen.

Supported fields:

- `enabled`: show or hide the card.
- `title`: heading, up to 90 characters.
- `body`: message, up to 280 characters.
- `backgroundColor`: six-digit hexadecimal RGB color.
- `accentColor`: six-digit hexadecimal RGB color.
- `imageUrl`: optional HTTPS image URL. Leave empty to use the built-in icon.

The app fetches the JSON over HTTPS and caches the latest valid section locally.
When the network is unavailable it uses the cached copy. A changed JSON file is
picked up on the next app launch; changing it does not trigger an APK workflow.

Only this content card is remotely configurable today. It does not remotely
change the launcher icon, app code, booking rules, queue logic or screens.

## Example

```json
{
  "barbers": {
    "enabled": true,
    "title": "خدمتك أكثر تنظيماً",
    "body": "تابع الحجوزات والطابور والإعلانات من مكان واحد.",
    "backgroundColor": "#171719",
    "accentColor": "#FFB547",
    "imageUrl": ""
  },
  "customers": {
    "enabled": true,
    "title": "دورك أصبح أسهل",
    "body": "تابع حالة دورك واقرأ آخر إعلانات BARBERLY من داخل التطبيق.",
    "backgroundColor": "#171719",
    "accentColor": "#FFB547",
    "imageUrl": ""
  }
}
```

Use only trusted HTTPS image hosts. The app validates color format and image
scheme and falls back safely when a value is invalid.
