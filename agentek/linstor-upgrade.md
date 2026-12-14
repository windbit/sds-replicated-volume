# LINSTOR 1.32.1 staging candidate

SDS v0.9.23 runs LINSTOR 1.24.2. The replacement image upgrades controller, satellite, and common packages together. LINSTOR 1.32.1 includes the [free-space lock fix](https://github.com/LINBIT/linstor-server/commit/6918cacbcc0eb39f1b54ebc3c484b8e264eee3ed) and [DRBD adjust follow-up](https://github.com/LINBIT/linstor-server/commit/2071d8a3fcf0e556d4872271551591f8f37cf59c).

## Prepare the packages

Build the ALT Linux `linstor-common`, `linstor-controller`, and `linstor-satellite` noarch RPMs from LINBIT tag `v1.32.1` (`e04f98efc3aeb643cf109ffd322a4f2506000da1`). Initialize `linstor-common` at `50c7e382d291a279c1d432e90f7f8284017e9ec9`. Apply `agentek/linstor-1.32.1/deckhouse.patch` from the LINSTOR source root. The patch adapts the ALT RPM spec, device symlink repair, Kubernetes database initialization, Fabric8 deserialization, and property persistence.

Run the upstream archive target with Gradle 8.14.2. Build the resulting archive in ALT Linux with `rpmbuild -bb` as a regular user and use the patched `linstor.spec`. Run the property persistence and device symlink checks on staging.

```bash
git apply --check /path/to/sds-replicated-volume/agentek/linstor-1.32.1/deckhouse.patch
git apply /path/to/sds-replicated-volume/agentek/linstor-1.32.1/deckhouse.patch
make tarball FORCE=1
```

Build the experimental image with the three patched RPMs:

```bash
bash agentek/build-linstor-candidate.sh /path/to/alt-rpms
```

The recipe installs the packages over the pinned Deckhouse base, checks all three installed versions and JARs, and copies the fork's cleaner and controller liveness script. It produces the local tag `agentek-sds-linstor-server:1.32.1-candidate`.

The local build and RPM upgrade completed on ALT p11. Both launchers reported 1.32.1 with the image's Java 11. The DRBD tools reported 9.36.0.

## Validate the upgrade

1. Restore a LINSTOR metadata backup into a separate test cluster. Verify the restore procedure with the old image before running the new controller. The new controller runs Kubernetes CRD migrations, including moving DRBD ports to nodes. Rollback requires the pre-upgrade metadata and the matched old images. Rehearse this before approving the release.
2. Verify controller startup against existing metadata and Deckhouse CRDs. Confirm property persistence and quorum after restarting the controller.
3. Rehearse a coordinated controller and satellite transition. [Controller authentication](https://github.com/LINBIT/linstor-server/blob/v1.32.1/controller/src/main/java/com/linbit/linstor/core/apicallhandler/controller/internal/CtrlAuthResponseApiCallHandler.java#L180) compares all three version components and reports `VERSION_MISMATCH` for an old satellite. Plan for interruptions to storage management during the transition. The satellite DaemonSet uses `OnDelete`. Verify that all satellite pods have the candidate image and that the controller reports every node online.
4. Verify existing test volume I/O, two diskful replicas, snapshot restore, create, attach, and delete. Use the same `sds-thin-local` 2 GiB probe under comparable resource counts on both versions. Compare placement-to-`UpToDate` and `UpToDate`-to-PV registration independently. Record failed attempts and test cleanup.
5. After validation, publish a versioned candidate image and pin its digest in the bundle's `files/agentek-linstor-server-image.txt`. Publish the bundle and release under a new SDS version and check the pull policy and rollout procedure before approval.
