// SPDX-License-Identifier: Apache-2.0

import Darwin
import EndpointSecurity
@testable import S6Client
@testable import S6Shared
import Security
import Testing

/// The client's tables against the SDK's constants. EndpointSecurity and Security are imported here for their
/// constants only: no function of either is called.
struct SystemConstantsTests {
    @Test(arguments: [
        (EventKind.processStart, ES_EVENT_TYPE_NOTIFY_EXEC),
        (.fork, ES_EVENT_TYPE_NOTIFY_FORK),
        (.processEnd, ES_EVENT_TYPE_NOTIFY_EXIT),
        (.permissionChange, ES_EVENT_TYPE_NOTIFY_TCC_MODIFY),
        (.startupItemAdded, ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_ADD),
        (.startupItemRemoved, ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_REMOVE),
        (.fileOpen, ES_EVENT_TYPE_NOTIFY_OPEN),
    ])
    func `each kind is the system's notification of its name, and back`(kind: EventKind, event: es_event_type_t) {
        #expect(kind.systemEvent == event)
        #expect(EventKind.of(systemEvent: event) == kind)
    }

    @Test func `of every event type the SDK declares, exactly the seven notifications are read`() {
        let allowed: Set<UInt32> = [
            ES_EVENT_TYPE_NOTIFY_EXEC, ES_EVENT_TYPE_NOTIFY_FORK, ES_EVENT_TYPE_NOTIFY_EXIT,
            ES_EVENT_TYPE_NOTIFY_TCC_MODIFY, ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_ADD,
            ES_EVENT_TYPE_NOTIFY_BTM_LAUNCH_ITEM_REMOVE, ES_EVENT_TYPE_NOTIFY_OPEN,
        ].reduce(into: []) { $0.insert($1.rawValue) }
        var read: Set<UInt32> = []
        for raw in 0 ... ES_EVENT_TYPE_LAST.rawValue + 8 where EventKind.of(systemEvent: es_event_type_t(raw)) != nil {
            read.insert(raw)
        }
        #expect(read == allowed)
        #expect(Set(EventKind.ordered.map(\.systemEvent.rawValue)) == allowed)
    }

    @Test func `every kind a client subscribes to is one of the seven, and each belongs to one client`() {
        let subscribed = ClientRole.ordered.flatMap(\.kinds)
        #expect(subscribed.count == EventKind.ordered.count)
        #expect(Set(subscribed) == Set(EventKind.ordered))
        #expect(ClientRole.files.kinds.map(\.systemEvent) == [ES_EVENT_TYPE_NOTIFY_OPEN])
    }

    @Test func `only a notification is read`() {
        #expect(SystemAction.isNotification(ES_ACTION_TYPE_NOTIFY))
        // Raw value 0 is the other action type, the authorization request.
        #expect(!SystemAction.isNotification(es_action_type_t(0)))
    }

    @Test func `permission changes follow the SDK`() {
        #expect([
            ES_TCC_EVENT_TYPE_UNKNOWN,
            ES_TCC_EVENT_TYPE_CREATE,
            ES_TCC_EVENT_TYPE_MODIFY,
            ES_TCC_EVENT_TYPE_DELETE,
        ]
        .map { PermissionChangeType.from(raw: $0.rawValue) } == [.unknown, .create, .modify, .delete])
        #expect([
            ES_TCC_AUTHORIZATION_RIGHT_DENIED, ES_TCC_AUTHORIZATION_RIGHT_UNKNOWN, ES_TCC_AUTHORIZATION_RIGHT_ALLOWED,
            ES_TCC_AUTHORIZATION_RIGHT_LIMITED, ES_TCC_AUTHORIZATION_RIGHT_ADD_MODIFY_ADDED,
            ES_TCC_AUTHORIZATION_RIGHT_SESSION_PID, ES_TCC_AUTHORIZATION_RIGHT_LEARN_MORE,
        ].map { AuthorizationRight.from(raw: $0.rawValue) } == [
            .denied, .unknown, .allowed, .limited, .addModifyAdded, .sessionProcess, .learnMore,
        ])
        #expect([
            ES_TCC_AUTHORIZATION_REASON_NONE, ES_TCC_AUTHORIZATION_REASON_ERROR,
            ES_TCC_AUTHORIZATION_REASON_USER_CONSENT, ES_TCC_AUTHORIZATION_REASON_USER_SET,
            ES_TCC_AUTHORIZATION_REASON_SYSTEM_SET, ES_TCC_AUTHORIZATION_REASON_SERVICE_POLICY,
            ES_TCC_AUTHORIZATION_REASON_MDM_POLICY, ES_TCC_AUTHORIZATION_REASON_SERVICE_OVERRIDE_POLICY,
            ES_TCC_AUTHORIZATION_REASON_MISSING_USAGE_STRING, ES_TCC_AUTHORIZATION_REASON_PROMPT_TIMEOUT,
            ES_TCC_AUTHORIZATION_REASON_PREFLIGHT_UNKNOWN, ES_TCC_AUTHORIZATION_REASON_ENTITLED,
            ES_TCC_AUTHORIZATION_REASON_APP_TYPE_POLICY, ES_TCC_AUTHORIZATION_REASON_PROMPT_CANCEL,
        ].map { AuthorizationReason.from(raw: $0.rawValue) } == [
            .noReason, .error, .userConsent, .userSet, .systemSet, .servicePolicy, .mdmPolicy, .serviceOverridePolicy,
            .missingUsageString, .promptTimeout, .preflightUnknown, .entitled, .appTypePolicy, .promptCancel,
        ])
        #expect([
            ES_TCC_IDENTITY_TYPE_BUNDLE_ID, ES_TCC_IDENTITY_TYPE_EXECUTABLE_PATH, ES_TCC_IDENTITY_TYPE_POLICY_ID,
            ES_TCC_IDENTITY_TYPE_FILE_PROVIDER_DOMAIN_ID,
        ].map { IdentityType.from(raw: $0.rawValue) } == [.bundleID, .executable, .policy, .fileProviderDomain])
    }

    @Test func `startup items and new clients follow the SDK`() {
        #expect([
            ES_BTM_ITEM_TYPE_USER_ITEM, ES_BTM_ITEM_TYPE_APP, ES_BTM_ITEM_TYPE_LOGIN_ITEM, ES_BTM_ITEM_TYPE_AGENT,
            ES_BTM_ITEM_TYPE_DAEMON,
        ].map { StartupItemType.from(raw: $0.rawValue) } == [.userItem, .app, .loginItem, .agent, .daemon])
        #expect([
            ES_NEW_CLIENT_RESULT_SUCCESS, ES_NEW_CLIENT_RESULT_ERR_INVALID_ARGUMENT, ES_NEW_CLIENT_RESULT_ERR_INTERNAL,
            ES_NEW_CLIENT_RESULT_ERR_NOT_ENTITLED, ES_NEW_CLIENT_RESULT_ERR_NOT_PERMITTED,
            ES_NEW_CLIENT_RESULT_ERR_NOT_PRIVILEGED, ES_NEW_CLIENT_RESULT_ERR_TOO_MANY_CLIENTS,
        ].map { NewClientOutcome.from(raw: $0.rawValue) } == [
            .success, .invalidArgument, .internalError, .notEntitled, .notPermitted, .notPrivileged, .tooManyClients,
        ])
        #expect(OwnerBucket.nobodyNumber == uid_t(bitPattern: -2))
    }

    @Test func `open flags and signing flags follow the SDK`() {
        #expect(FileAccess.readFlag == FREAD)
        #expect(FileAccess.writeFlag == FWRITE)
        #expect(SigningFlags.adHoc == SecCodeSignatureFlags.adhoc.rawValue)
        #expect(ClientSigningFlags.valid == SecCodeStatus.valid.rawValue)
    }

    @Test func `of every validation category the SDK declares, which make a program ours and which a browser`() throws {
        #expect(SignatureCategory.development == ES_CS_VALIDATION_CATEGORY_DEVELOPMENT.rawValue)
        #expect(SignatureCategory.developerID == ES_CS_VALIDATION_CATEGORY_DEVELOPER_ID.rawValue)
        #expect(SignatureCategory.platform == ES_CS_VALIDATION_CATEGORY_PLATFORM.rawValue)
        #expect(SignatureCategory.appStore == ES_CS_VALIDATION_CATEGORY_APP_STORE.rawValue)
        let declared = [
            ES_CS_VALIDATION_CATEGORY_INVALID, ES_CS_VALIDATION_CATEGORY_PLATFORM,
            ES_CS_VALIDATION_CATEGORY_TESTFLIGHT, ES_CS_VALIDATION_CATEGORY_DEVELOPMENT,
            ES_CS_VALIDATION_CATEGORY_APP_STORE, ES_CS_VALIDATION_CATEGORY_ENTERPRISE,
            ES_CS_VALIDATION_CATEGORY_DEVELOPER_ID, ES_CS_VALIDATION_CATEGORY_LOCAL_SIGNING,
            ES_CS_VALIDATION_CATEGORY_ROSETTA, ES_CS_VALIDATION_CATEGORY_OOPJIT, ES_CS_VALIDATION_CATEGORY_NONE,
        ]
        #expect(declared.filter { SignatureCategory.isOurs($0.rawValue) } == [
            ES_CS_VALIDATION_CATEGORY_DEVELOPMENT, ES_CS_VALIDATION_CATEGORY_DEVELOPER_ID,
        ])
        #expect(declared.filter { SignatureCategory.isBrowsers($0.rawValue, signer: .platform) } == [
            ES_CS_VALIDATION_CATEGORY_PLATFORM,
        ])
        let team = try #require(BrowserTeam(Array("BROWSER123".utf8)))
        #expect(declared.filter { SignatureCategory.isBrowsers($0.rawValue, signer: .team(team)) } == [
            ES_CS_VALIDATION_CATEGORY_APP_STORE, ES_CS_VALIDATION_CATEGORY_DEVELOPER_ID,
        ])
    }
}
