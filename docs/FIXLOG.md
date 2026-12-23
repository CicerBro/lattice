# Lattice fixes

## Graphics during launch

A restored session briefly drew the full login background. Sampling showed a large transient graphics footprint during startup. The app now waits for session lookup to finish before drawing the login gradient. Interaction peaks remain under investigation.

Rule: Sample physical memory through startup and interaction, then compare categories at peak and rest.

## Unavailable encrypted history

After password sign-in on a new device, older messages all showed the same generic error. The device lacked the old message keys, and the UI discarded the SDK's reason. The timeline now reports specific causes where possible, links to Account settings and retries affected sessions after verification or recovery.

Rule: Test recovery on an already open encrypted timeline with history created by another device.
