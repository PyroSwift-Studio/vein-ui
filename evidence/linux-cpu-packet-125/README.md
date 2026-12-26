# #125 direct Wayland CPU packet prerequisite, portable source proof only

Source `e763d50ff32f80cc52ede19287aa3b1f0598a7a9`, tree
`2bfb8ad690dc1ba8ea7b478848ab81c6f2ac0194`, based on reviewed #148
candidate `4c9344a65a2bd1f78b8cb2f439026812e2bcbc8b`. Existing #128
direct wl_shm witness and #139 receipt reducer remain the transport and
receipt owner. The new opt-in mode uses their existing surface and
next-commit feedback association, not a second shell. It produces a
QuadInst packet through the actual #148 CPU opaque span/fill core,
compares the XRGB8888 memfd backing bytes (and atomic malformed-packet
refusal) before buffer attach. Actual native compilation/Wayland feedback
for these new bytes remain pending.

Portable Mac arm64 verification:
- Stage routine itself ran against exact local Blood source
  `0d07ddcf89721ce27cff19f8a346029fc0f28937`, UI tree
  `7111e3714d6d4dee768ee731dde412490493e1c9`, only extracting the exact
  shared CPU header. Hashes: header
  `aae8350eea0566b721a9db33686f732f557f27ff651d19562aa70c3ff9479ffd`,
  pinned `mac/ui_types.h`
  `653f6a698ece2b21ea0c631c396ff56f465affcc02e362297194cc9c2af26426`,
  pinned `ui_clips.h`
  `d24502cd826fe0b789783e8beb695506c5002dfd3d96841538759559f7a678d9`.
- Strict C11 `-O2 -Wall -Wextra -Werror` portable packet test:
  `WAYLAND_CPU_PACKET_ORACLE_OK frames=2 pixels=1890 atomic_refusal=1`.
- Existing pure receipt reducer C11 `-Wall -Wextra -Werror -pedantic`:
  `RECEIPT_REDUCER_OK`.
- Runner parsed with Python AST; no compositor launched, no native
  Wayland client compiled/executed, no user display or GPU accessed.
  No default shell/WSI changes, no engine Tree authority, no physical
  monitor claim.

#125 remains open. The next native check is one approved isolated
Weston invocation with the new optional CPU mode, requiring distinct
feedback IDs on the two actual CPU packet commits, validated backing
pixels, preserved absent/discarded controls and buffer/owned-compositor
cleanup. Product shell integration must serialize configure/min-size/
hide transitions with content commit and keep presentation authority
separate from submission/retirement.

## WSL prerequisite blocked

Converged source `8a1c5a3aac6b3e5e3c6eff3be8604fa3977114cd`,
tree `640e8876962d514661780b567c3b8877194654a0`, onto verified main
`077ac920e00a32d40aca7a9305af1d9d0ac3b320`. Fixture and prior
evidence bytes unchanged relative to reviewed `15a473957eff1d2b6cfaf0d11bd1bdd26b5878f0`.
Transferred exact Git archive SHA-256
`2f425932522b60adc161c6f8af3c0a99c945911f9403ba76cb453276e8914636`
(38,951 bytes), verified on Windows and WSL; extraction and pinned
Blood UI tree check succeeded. WSL prerequisite check then returned
exit 4, `missing clang`. No native compilation, CPU packet execution,
Weston startup, feedback request, display or receipt obtained.
The prerequisite request stopped here without installation or
alternate compiler retry. Two earlier shell argument-conversion
failures did not reach fixture execution. No compositor or fixture
process was started, so there was no runtime cleanup to confirm.
This is a blocked host prerequisite, not a compositor failure or
a native GO. The independent portable test remains the only new
packet evidence.
