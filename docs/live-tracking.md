# Live tracking mobile integration

## Flutter dependencies
Passenger and operator apps use `flutter_map` with `latlong2` and OpenStreetMap tiles. The driver app additionally uses `geolocator`. Run `flutter pub get` inside each app directory.

## Driver permissions and runtime behavior
The driver app requests foreground location permission when an assigned trip enters `boarding` or `in_progress`. It reports a GPS fix after the device location stream emits, and requests another update after 15 metres of movement. Location sharing stops when the trip leaves those statuses or the trip screen is closed. This implementation is foreground-only; it does not claim background tracking.

For Android platform projects, add these permissions to `android/app/src/main/AndroidManifest.xml` above the `<application>` element:

```xml
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
```

No `ACCESS_BACKGROUND_LOCATION` permission is requested. iOS projects need the appropriate `NSLocationWhenInUseUsageDescription` entry.

## Passenger and operator maps
Passenger tracking is available only for confirmed bookings, as enforced by the API. Operator tracking is scoped by the API to the operator's own organization. Both screens refresh every 20 seconds while visible. A missing or stale location is shown as such; the map does not fabricate a bus position.

## OpenStreetMap tile use
The app currently uses the public `tile.openstreetmap.org` raster endpoint and includes attribution. This is suitable for development and light testing only. Follow the OpenStreetMap tile usage policy; do not bulk-download tiles or assume a free production tile SLA. For sustained production traffic, select a tile provider or host tiles under a service with an appropriate usage agreement.

## Limitations
- Foreground-only driver location sharing; closing the trip screen stops updates.
- GPS reporting requires network connectivity and device location permission.
- Maps show the latest recorded point, not a continuous route trace.
- The API returns the stored scheduled arrival estimate; no traffic-aware ETA is calculated.
- Android/iOS native platform folders are not present in this source archive, so permissions must be added when generating those platform projects.
