# LINSTOR 1.32.1 staging candidate

SDS v0.9.23 runs LINSTOR 1.24.2. The replacement image upgrades controller, satellite, and common packages together. LINSTOR 1.32.1 includes the [free-space lock fix](https://github.com/LINBIT/linstor-server/commit/6918cacbcc0eb39f1b54ebc3c484b8e264eee3ed) and [DRBD adjust follow-up](https://github.com/LINBIT/linstor-server/commit/2071d8a3fcf0e556d4872271551591f8f37cf59c).

## Prepare the packages

Build the ALT Linux `linstor-common`, `linstor-controller`, and `linstor-satellite` noarch RPMs from LINBIT tag `v1.32.1` (`e04f98efc3aeb643cf109ffd322a4f2506000da1`). The existing werf RPM recipe is the starting point. Use the `linstor-common` source revision required by that tag.

| Existing patch | Status against 1.32.1 |
|---|---|
| 001, 005 | Rebase ALT RPM metadata and the container JRE dependencies against the new spec. |
| 002 | Port or verify the upstream replacement for the missing-device-symlink workaround. |
| 003, 004 | Rebase or prove equivalent Kubernetes DB initialization and Fabric8 handling. Test with Deckhouse CRD schemas. |
| 006 | Applies cleanly. Include it and run the property persistence test. |

Build the experimental image with the three patched RPMs:

```bash
bash agentek/build-linstor-candidate.sh /path/to/alt-rpms
```

The recipe installs the packages over the pinned Deckhouse base, checks all three installed versions and JARs, and copies the fork's cleaner and controller liveness script. It produces the local tag `agentek-sds-linstor-server:1.32.1-candidate`.

## Validate the upgrade

1. Restore a LINSTOR metadata backup into a separate test cluster. Verify the restore procedure with the old image before running the new controller. The new controller runs Kubernetes CRD migrations, including moving DRBD ports to nodes. Rollback requires the pre-upgrade metadata and the matched old images. Rehearse this before approving the release.
2. Verify controller startup against existing metadata and Deckhouse CRDs. Confirm property persistence and quorum after restarting the controller.
3. Check mixed-version behavior on the test cluster. The production satellite DaemonSet uses `OnDelete`, so an image update alone leaves existing satellite processes on the previous version. Verify all running component versions and node connectivity after the transition.
4. Verify existing test volume I/O, two diskful replicas, snapshot restore, create, attach, and delete. Use the same `sds-thin-local` 2 GiB probe under comparable resource counts on both versions. Compare placement-to-`UpToDate` and `UpToDate`-to-PV registration independently. Record failed attempts and test cleanup.
5. After validation, publish a versioned candidate image and pin its digest in the bundle's `files/agentek-linstor-server-image.txt`. Publish the bundle and release under a new SDS version and check the pull policy and rollout procedure before approval.
