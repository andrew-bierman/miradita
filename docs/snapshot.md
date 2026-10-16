# Initial export scope

This is a fresh-history export of a committed development baseline, deliberately separate from the active app checkout. It includes native source, generated Xcode project, deterministic tests, original app icon assets and selected synthetic local servers. It excludes uncommitted fixes and is not the currently deployed build.

Excluded: original Git history; internal release/handoff/review records; device screenshots; build caches and result bundles; credential/profile helpers; private live-resource adapters and collectors; machine-specific deployment scripts and settings. Generic fixture domains replace private hostnames; app bundle identifiers use a neutral development namespace. Private-range addresses remaining in validation tests are synthetic input classes, not deployment endpoints.

Real auth/configuration acceptance, transport policy fixes, public review access, signing, owner metadata and device acceptance remain tracked gates. No Apple upload, public hosting, public source visibility or production readiness is asserted.
