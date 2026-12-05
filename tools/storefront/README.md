# Private iPad storefront capture

This manual-only workflow captures the account-free demo on a fresh 13-inch iPad simulator. It verifies the preserved Miradita 1.0 build-4 inputs against a pinned Git baseline and all 136 release source hashes, then runs the existing Release simulator UI test. The corresponding signed device build is already linked in App Store Connect.

The workflow is for a private andrew-bierman/miradita Actions run with confirmed included macOS minutes. It requires the reviewed, pinned miradita-build4-private-input artifact in the same repository. The input contains a source snapshot, the baseline Git archive, and a sanitized manifest. The snapshot and input package stay out of this PR. Stage them through the approved private runner transfer before dispatch. GitHub requires the manual workflow to exist on the default branch before dispatch.

The workflow uses the standard GitHub macOS 26 runner, verifies Xcode 26.5 and the required installed iPad runtime, and deletes only the simulator it creates. The job emits the native PNG and checksum receipt for independent visual and privacy review. No App Store Connect, production service, tester, or signing access is needed.

Run the local guards with python3 -B -m unittest discover -s tools/storefront -v. Use capture_ipad.py --help for the input-only smoke check.
