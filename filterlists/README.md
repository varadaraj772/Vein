# Bundled filter lists

**Credit:** EasyList and EasyPrivacy are written by [The EasyList authors](https://easylist.to/).

**License:** this folder's lists and the rules converted from them are used under the
[Creative Commons Attribution-ShareAlike 3.0 Unported](LICENSE) license. The lists are offered
under that license (or any later version) or the GNU GPL version 3 or later; see
[their terms](https://easylist.to/pages/licence.html). This is separate from the Apache-2.0
license of Vein's code.

**Snapshot taken:** 2026-12-24.

| File | Source | Version | Upstream commit |
|---|---|---|---|
| `easylist.txt` | <https://easylist.to/easylist/easylist.txt> | 202612241521 | `2d468ffbcbc2c965a2e4967995b334a9889b32f7` |
| `easyprivacy.txt` | <https://easylist.to/easylist/easyprivacy.txt> | 202612241516 | `49019062858b6d7f21ae79b12769514b396ddd38` |

Both are unmodified.

| File | What it is |
|---|---|
| `rules.json.gz` | **Modified form:** the lists converted to WebKit content rules by Vein, together with Vein's own filters (`vein_filters.blood`). Built into the binary |
| `REPORT.txt` | How many filters were converted and skipped, and why |

## Updating

Replace the two lists with new downloads, then from the repository root:

```sh
blood run vein.tools.main -- filterlists
tests/blocking_test.sh
```

Update the date, versions and commits above. `rules.json.gz` must exist for the converter itself
to build, so do not delete it first.

## What is converted

A network filter is converted only if WebKit can express what it means in Vein; `pkg/filters/convert.blood`
holds the rules. The rest are skipped and counted in `REPORT.txt`. Element hiding is not converted,
so empty ad boxes can remain.

Two differences remain between converted rules and Adblock:

- `third-party` is judged by WebKit, against the top-level page's registrable domain.
- `domain=` is matched against the URL of the frame making the request. An `about:blank` frame has
  no host of its own there.
