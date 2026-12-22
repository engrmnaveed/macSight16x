// SPDX-License-Identifier: Apache-2.0

import ApplicationServices
import AVFoundation
import Contacts
import CoreGraphics
import Darwin
import EventKit
import Foundation
import Photos

/// One of the host's own permissions that macOS has a prompt for: its button, its state without asking, and how it is
/// asked for. Asking is all the host does with any of them: it captures nothing and reads nothing, whatever the answer.
struct PermissionPrompt: Identifiable, Sendable {
    let kind: PermissionKind
    /// What the button says.
    let label: String
    /// The state, read without asking. The Documents folder has no call for that, so it has none.
    let state: (@Sendable () async -> PermissionState)?
    /// Asks, and gives what the call that asked came back with.
    let ask: @Sendable () async -> PermissionState

    var id: PermissionKind {
        kind
    }

    /// The ten prompts, in the order of the window's buttons. Full Disk Access has none: a person switches it on in
    /// System Settings.
    static let all: [PermissionPrompt] = [
        PermissionPrompt(
            kind: .camera, label: "Ask: camera", state: { captureState(.video) },
            ask: { await capture(.video) }
        ),
        PermissionPrompt(
            kind: .microphone, label: "Ask: microphone", state: { captureState(.audio) },
            ask: { await capture(.audio) }
        ),
        PermissionPrompt(
            kind: .screenRecording, label: "Ask: screen recording",
            state: { CGPreflightScreenCaptureAccess() ? .allowed : .notAllowed },
            ask: { await offMain { CGRequestScreenCaptureAccess() ? .allowed : .notAllowed } }
        ),
        PermissionPrompt(
            kind: .accessibility, label: "Ask: accessibility",
            state: { AXIsProcessTrusted() ? .allowed : .notAllowed },
            ask: { await offMain { askAccessibility() } }
        ),
        PermissionPrompt(
            kind: .inputMonitoring, label: "Ask: input monitoring",
            state: { CGPreflightListenEventAccess() ? .allowed : .notAllowed },
            ask: { await offMain { CGRequestListenEventAccess() ? .allowed : .notAllowed } }
        ),
        PermissionPrompt(
            kind: .documentsFolder, label: "Ask: Documents folder", state: nil,
            ask: { await offMain { openDocuments() } }
        ),
        PermissionPrompt(
            kind: .automation, label: "Ask: automation",
            state: { await offMain { automation(asking: false) } },
            ask: { await offMain { automation(asking: true) } }
        ),
        PermissionPrompt(
            kind: .contacts, label: "Ask: contacts", state: { contactsState() }, ask: { await contacts() }
        ),
        PermissionPrompt(
            kind: .calendars, label: "Ask: calendars", state: { calendarsState() }, ask: { await calendars() }
        ),
        PermissionPrompt(kind: .photos, label: "Ask: photos", state: { photosState() }, ask: { await photos() }),
    ]

    /// Runs a call that may wait for the person's answer away from the main thread, where such a call does not belong.
    private static func offMain(_ work: @escaping @Sendable () -> PermissionState) async -> PermissionState {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }

    // MARK: Camera and microphone

    private static func captureState(_ type: AVMediaType) -> PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: .allowed
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notAsked
        @unknown default: .unknown
        }
    }

    private static func capture(_ type: AVMediaType) async -> PermissionState {
        _ = await AVCaptureDevice.requestAccess(for: type)
        return captureState(type)
    }

    // MARK: Accessibility

    /// The key of the option that shows the prompt. The SDK declares it as a variable, which Swift 6 does not let a
    /// program read safely, so its text stands here, as macOS 27.2 gives it (**Verify**: with another text no prompt
    /// would come).
    private static let promptOption = "AXTrustedCheckOptionPrompt"

    private static func askAccessibility() -> PermissionState {
        AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary) ? .allowed : .notAllowed
    }

    // MARK: The Documents folder

    /// Opens the folder itself and closes it: no entry of it is listed and no file is opened. **Verify**: that opening
    /// the folder is enough for macOS to ask.
    private static func openDocuments() -> PermissionState {
        let descriptor = Darwin.open(NSHomeDirectory() + "/Documents", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else {
            return errno == EPERM || errno == EACCES ? .denied : .unknown
        }
        Darwin.close(descriptor)
        return .allowed
    }

    // MARK: Automation

    /// The app the host asks to control: the Finder, which always runs. The call asks for the permission and sends the
    /// Finder nothing (`AppleEvents.h`).
    private static let automationTarget = "com.apple.finder"

    private static func automation(asking: Bool) -> PermissionState {
        guard let target = NSAppleEventDescriptor(bundleIdentifier: automationTarget).aeDesc else {
            return .unknown
        }
        let answer = AEDeterminePermissionToAutomateTarget(
            target, AEEventClass(typeWildCard), AEEventID(typeWildCard), asking
        )
        return switch Int(answer) {
        case Int(noErr): .allowed
        case errAEEventNotPermitted: .denied
        case errAEEventWouldRequireUserConsent: .notAsked
        case procNotFound: .targetNotRunning
        default: .unknown
        }
    }

    // MARK: Contacts, calendars and photos

    private static func contactsState() -> PermissionState {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: .allowed
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notAsked
        default: .unknown
        }
    }

    private static func contacts() async -> PermissionState {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        return contactsState()
    }

    private static func calendarsState() -> PermissionState {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .allowed
        case .writeOnly: .limited
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notAsked
        default: .unknown
        }
    }

    private static func calendars() async -> PermissionState {
        _ = try? await EKEventStore().requestFullAccessToEvents()
        return calendarsState()
    }

    private static func photosState() -> PermissionState {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: .allowed
        case .limited: .limited
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notAsked
        @unknown default: .unknown
        }
    }

    private static func photos() async -> PermissionState {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return photosState()
    }
}
