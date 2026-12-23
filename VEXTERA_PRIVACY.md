# Vextera Privacy

Vextera releases are available for Android and Linux.

- [Matrix](#matrix)
- [Database](#database)
- [Encryption](#encryption)
- [App Permissions](#app-permissions)
- [Push Notifications](#push-notifications)
- [Reporting Content](#reporting-content)

## Matrix

Vextera connects to the Matrix homeserver you select. The app suggests
`extera.xyz` by default. Your homeserver's privacy policy governs the data it
handles. In federated rooms, other participating homeservers can also receive
room events.

Vextera contacts OpenStreetMap to display map tiles and GitHub to check for
Vextera releases. If you request a message translation, Vextera sends the
selected text to the configured translation service. The default is
`https://neurogate.extera.xyz`. The translation action is available in
unencrypted rooms.

## Database

Vextera caches Matrix data in a local SQLite database. It uses SQLCipher when it
can obtain a database encryption key and stores the key using the platform's
secure storage. An existing encrypted database requires its key to open. If
secure storage is unavailable when opening an unencrypted database, the app can
continue with an unencrypted database.

## Encryption

Vextera supports HTTPS connections and uses vodozemac for Matrix end-to-end
encryption. In encrypted rooms, homeservers relay encrypted message content.
Homeservers still handle metadata needed to route and deliver events.

## App Permissions

On Android, Vextera uses internet access to connect to the services described
above. It can show notifications and use vibration for alerts. Microphone and
camera access support voice messages, photos and calls. Storage access on
applicable Android versions supports attaching and saving files. If you choose
to share your current location, the app reads it from your device and sends the
coordinates to the room over Matrix. Android call integration also uses audio,
Bluetooth, phone and foreground service permissions.

Optional notification access lets Vextera match its colors to the current song
on Android. Vextera uses this permission only to get cover art from media
sessions and does not read notifications. It processes covers in memory without
storing or sending them.

On Linux, Vextera uses the desktop notification service for local notifications
and the system keyring for database key storage.

## Push Notifications

The Android release build uses UnifiedPush with a distributor installed on
your device. The release workflow leaves Firebase Cloud Messaging disabled.
Without a UnifiedPush distributor, the release build has no remote push
delivery. On Linux, Vextera generates desktop notifications from Matrix sync
while the app is running.

Vextera registers the UnifiedPush endpoint with your Matrix homeserver as the
push key. When the distributor's endpoint advertises a Matrix gateway,
Vextera configures the homeserver to use that gateway. Otherwise it uses
`https://matrix.gateway.unifiedpush.org/_matrix/push/v1/notify`. The app uses
the upstream Matrix pusher ID prefix `xyz.extera.next` with a Matrix device ID
suffix. The Android package ID is `de.devfin.vextera`.

The default Matrix push format is `event_id_only`. It requests event and room
identifiers, counts such as unread messages, and delivery information such as
the push key. The homeserver constructs the payload. On receipt, the app can
fetch event details from the homeserver to display the notification.

## Reporting Content

Use the **Report** action on a message and enter a reason to submit the report
to your Matrix homeserver. The report includes the room and event identifiers
and your reason. The homeserver handles moderation.
