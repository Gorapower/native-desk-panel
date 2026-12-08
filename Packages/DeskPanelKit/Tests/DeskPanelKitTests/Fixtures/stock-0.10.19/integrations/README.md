Recorded from an unmodified PhoneBox agent 0.10.19 (linux-x64 release, SHA256SUMS checked), run isolated with
`--port 18765` and a scratch HOME/XDG directory, with OBS, Discord, Spotify and Plex not configured (no account was
connected) and a page holding `obs`, `discord`, `media-queue`, `spotify-library`, `plex-queue` and `obs-scenes`
widgets with their options left empty. Reads and the refusal POSTs went to the settings port (127.0.0.1); over the
Wi-Fi port with the paired key the same reads answer the same, `/api/controls/plex/check`, `/api/controls/plex/playlists`
and `/api/obs-test` answer 403 with an empty body, and any request with an `Origin` header answers 403.

Files ending in `-400`/`-409` are the bodies of those statuses; the others were answered with 200.
