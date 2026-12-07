# No.009 AR spatial placement — experimental stage
Base: e91192f0994cc0111050b3db5290fec564192af9 (both native jobs and full regression suite passed before changes).

- iOS: optional ARKit/SceneKit horizontal plane raycast, ARAnchor, existing creature mesh as actual 3D geometry, scale and yaw, reset, session pause, return to normal camera.
- Android: optional ARCore 1.48.0, horizontal plane hit test, Anchor, OpenGL ES camera background and real 3D mesh, scale/yaw/reset, light estimate, pause/resume and return.
- Separate AR placement mode intentionally uses static neutral creature meshes. Breath, animations, six magic effects, face targeting, photo/video, depth occlusion and convincing ground shadows are NOT integrated into AR mode yet. They remain in normal camera mode. No photo/movie import changes.
- Device acceptance: supported and unsupported devices, permission refusal, install cancellation, repeated camera/AR switching, tracking loss, repositioning, orbiting, size/yaw, background/foreground, rotation, thermal/memory. Build and device checks must be reported separately.
- No paid purchases, signing or store uploads. Main and prior audit branch preserved. Native workflow limited to this branch.
