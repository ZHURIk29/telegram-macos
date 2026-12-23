p = "packages/PlatformMac/Sources/PlatformMac/MacSystemServices.swift"
s = open(p, encoding="utf8", newline="").read().replace("\r\n", "\n")
head = "final class MacPasskeys: NSObject, PlatformPasskeys, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {"
assert s.count(head) == 1
s = s.replace(head, "final class MacPasskeys: NSObject, PlatformPasskeys {")
first = "    @available(macOS 12.0, *)\n    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization"
assert s.count(first) == 1
s = s.replace(first, "}\n\n@available(macOS 12.0, *)\nextension MacPasskeys: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {\n" + first)
open(p, "w", encoding="utf8", newline="\n").write(s)
print("passkeys patched")
