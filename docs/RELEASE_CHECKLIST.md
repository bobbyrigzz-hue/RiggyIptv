# RiggyIPTV release checklist

- [ ] GitHub Actions build is green; unit tests pass.
- [ ] Signing secrets set; the release shows "Signed release build".
- [ ] Keystore and password backed up privately.
- [ ] Installed with Downloader on a Fire OS Fire TV Stick; app tile and banner look right.
- [ ] Full remote-only walkthrough (TESTING_REPORT.md, manual QA plan) on Fire TV and Android TV.
- [ ] Tested with at least two authorised Xtream providers and one M3U playlist.
- [ ] Large-catalogue and large-guide test on a 1 GB Fire TV Stick (no crash, acceptable load time).
- [ ] Network loss, dead stream and expired-account messages checked.
- [ ] VPN status checked with WireGuard or OpenVPN Connect, connected and disconnected.
- [ ] Updating over the previous version keeps playlists.
- [ ] No passwords visible in any error message.
- [ ] Privacy policy (PRIVACY.md) published somewhere users can read it, for example the GitHub repository.
- [ ] Download link (and short link) tested from Downloader.
