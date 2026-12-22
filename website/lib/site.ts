const repo = "https://github.com/niranjan-7/valey";

export const site = {
  name: "Valey",
  version: "0.2.1 beta",
  // Each GitHub Release holds the signed APKs and SHA256SUMS.txt. Link to the
  // list: releases/latest skips pre-releases, which is what the beta is.
  downloadUrl: `${repo}/releases`,
  checksumsUrl: `${repo}/releases`,
  developer: "langris",
  threatModelUrl: "#limits",
  // GitHub's private vulnerability reporting, as described in SECURITY.md.
  securityUrl: `${repo}/security/advisories/new`,
  feedbackUrl: `${repo}/issues`,
};
