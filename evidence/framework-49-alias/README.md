# Cross-revision key alias regression

The pinned Blood ID hash is not injective: distinct keys
`abcdefghijklmnop` and `yjklmnopqbcdefgh` produce the same group or sibling ID.
An adversarial replacement used to be admitted as a same-owner edit.

- Red: exact 3679556 engine and both new tests, pinned local compiler:
  20/22 passed, both collision tests failed at the transactional Duplicate
  assertions, zero refused. See red.txt.
- Green: the same two tests plus the original 20 passed; all seven separate
  compile-negative fixtures refused exactly as expected.
- The new tests also preserve a pending receipt on rejected replacement,
  dispatch the prior action, and remove/reinsert the alias without confirming
  the intermediate frame. The new owner has a different generation; the stale
  saved focus and action are rejected.
- The second test exercises an ancestor alias crossing the typed/legacy seam.
- Reproduce: `scripts/identity.sh <Blood-v0.0.22-pin>`. Source and evidence
  hashes refer to this candidate rather than the historical framework-49
  manifest. Logical FakeShell evidence is not a native presentation proof.
