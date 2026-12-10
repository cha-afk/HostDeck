import Foundation

// ssh calls this same binary as SSH_ASKPASS: answer password prompts from the saved passwords, then exit.
if let id = ProcessInfo.processInfo.environment["HOSTDECK_ASKPASS_ID"] {
    let prompt = CommandLine.arguments.dropFirst().joined(separator: " ").lowercased()
    // Only answer real password prompts; anything else (host key questions, passphrases) is declined.
    guard prompt.contains("password"), let pw = SavedPasswords.password(for: id) else { exit(1) }
    print(pw)
    exit(0)
}

HostDeckApp.main()
