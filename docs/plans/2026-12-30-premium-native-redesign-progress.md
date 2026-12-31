# Premium native redesign: progress

| ID | Status | Evidence |
| --- | --- | --- |
| Audit | Done | Findings in the plan |
| F0 | Done | `InterfacePreferencesTests` |
| W1 | Done | 1101 tests passed on `redesign/updates`; the live test found 0.1.0 (172) |
| W2 | Merged, visual check pending | 1111 tests passed on `redesign/navigation` with W3 merged; live feel and Liquid Glass not seen yet |
| W3 | Merged, visual check pending | 1088 tests passed on `redesign/colour`; weakest text contrast 6.74:1 dark, 4.85:1 light; CPU of an active window unmeasured |
| W4 | Merged, visual check pending | 1122 tests passed on `redesign/screens`; animations not seen running yet |
| W5 | In progress | Two code reviews closed: 15 findings fixed (`ccd0aa8`, `1eefc3d`), 1152 tests pass; live screen, motion and CPU checks wait for an unlocked display |
| W6 | Not started | |
| W7 | In progress | Ported on `redesign/pro` (private), 1101 tests pass; live check, version, signing and installation pending |
| W8 | In progress | Release tools and deploy workflow updated on `redesign/pro`; screenshots, copy and deployment pending |
