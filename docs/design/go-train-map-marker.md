# GO train map marker asset

## Live formations · 2026-12-11

The app uses two transparent overhead renders from the tapered 3D model, `GOMapCab` and `GOMapCoach`. Each formation includes two outward-facing cabs. The live feed’s `Cars` value selects 6, 10 or 12 total cars. Missing and unsupported counts use the original locomotive. The trip summary card’s nearest-size artwork rule is independent.

The network map places the middle coupling at the interpolated location, samples the rail shape on either side, and rotates each car between its couplings. All three maps use projected rail vertices and walk screen distances outward from the middle coupling. Cars beyond the end of the available geometry continue along the terminal tangent. Heading is the fallback when a projection is unavailable. Marker lengths are schematic and stay readable as the map zooms. The 3D files are design sources only.

[Compare the three lengths](go-six/index.html) on a simulated curve. [Six cars](go-six/GO-six.glb) · [Ten cars](go-10/GO-10.glb) · [Twelve cars](go-12/GO-12.glb)

## Original locomotive fallback

Created 2026-12-07 with the built-in image generation tool.

Asset: `GOTrainMapTop` in the Illustrations asset catalogue. Transparent PNG, nose points up. Render with original colours and preserve aspect ratio. For unknown counts, used by both the inline route snapshot (`TripCorridorStaticMap`) and expanded live map (`ShellLiveTrainMarker`). Both preserve aspect ratio inside 24 × 64 points, centered on the reported train coordinate with the existing 36-point line-colour halo and shadow. Heading uses the feed’s valid `Course` (0–360 degrees), falling back to GPS displacement of at least 25 metres when moving. Explicitly stopped trains keep their last heading, including when the feed resets Course to zero. Initial reports without course use the nearest segment of the trip-ordered route within 1,200 metres; if no direction is available the avatar remains north-up. Expanded maps subtract the camera heading; north-up snapshots rotate their drawing context. Snapshot caching includes heading so course-only updates redraw.

## Generation prompt

Use case: stylized-concept.
Asset type: production transparent PNG sprite for a native iOS live train map annotation.
Primary request: one single GO Transit commuter diesel locomotive, seen from exactly overhead, orthographic top-down view, nose pointing toward the top of the image. Recognizable green and white GO Transit livery, angular tapered green cab nose, a narrow dark windshield band at the front, pale silver roof with restrained dark radiator grille panels and two simplified circular fan details, thin green side edges. Compact friendly premium 3D map vehicle style with crisp silhouette and very restrained depth shading, like a polished navigation app vehicle marker. One locomotive only, no passenger cars.
Composition: tall narrow centered locomotive, approximately 2.8 times as long as wide; fit entire locomotive in the canvas with generous transparent margins. Roof dominates view. Perfectly vertical aligned centerline. Symmetric geometry.
Lighting: soft neutral studio shading on the object only, sufficient edge contrast over both light and dark maps.
Constraints: actual transparent background, no ground plane, no tracks, no scenery, no map, no label, no lettering, no invented GO logo, no watermark, no circular badge, no large drop shadow. Not an isometric or side view. Keep large clear color regions and avoid tiny photoreal texture; designed to read at 24 by 64 pixels.
