# Spike reports

Short investigations that answer a question the plan depends on, with evidence. The list of spikes and why each matters is in [`../../planning/roadmap.md`](../../planning/roadmap.md) §3.

Each report:

- states the question and the answer first;
- gives the commands that reproduce every figure in it;
- marks anything that was not tested as **Verify**;
- ends with "keep the plan" or "change this".

Reports are public. They contain nothing specific to the machine or the person that produced them: no user names, home paths, host names, private addresses or lists of what was running.

| Spike | Report | Probe or prototype |
|---|---|---|
| S1 Content filter, watch-only | [S1-network-filter.md](S1-network-filter.md), for macOS 27.2.1; macOS 26 is still to be run | [`Scripts/spikes/s1-filter`](../../../Scripts/spikes/s1-filter) |
| S3 Capture path | Not written yet: it follows the sittings on the test Mac. [What sitting 1 showed](../../../Scripts/spikes/s3-capture/SITTING-1-REPORT.md) | [`Scripts/spikes/s3-capture`](../../../Scripts/spikes/s3-capture) |
| S7 Observation without entitlements | [S7-no-entitlement.md](S7-no-entitlement.md) | [`Scripts/spikes/s7-probe`](../../../Scripts/spikes/s7-probe) |
| S5 Menu bar meter | [S5-meter.md](S5-meter.md) | [`Scripts/spikes/s5-meter`](../../../Scripts/spikes/s5-meter) |
| S2 Sensors without root | [S2-sensors.md](S2-sensors.md) | [`Scripts/spikes/s2-probe`](../../../Scripts/spikes/s2-probe) |
