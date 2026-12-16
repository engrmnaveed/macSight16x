// SPDX-License-Identifier: Apache-2.0

// swiftformat:disable all

// Every name and spelling the host may not use beyond the rules it shares with the rest of the spike, in a comment,
// one to a line, for the self-test of Scripts/check-notify-only: each line must give exactly the finding it marks, with
// the name as its text, so that a name taken out of a list, or a pattern made narrower, is noticed. This file is never
// built: no target or package includes Scripts/fixtures.

// AVCaptureSession  // expect: capture=AVCaptureSession
// AVCaptureDeviceInput  // expect: capture=AVCaptureDeviceInput
// AVCaptureScreenInput  // expect: capture=AVCaptureScreenInput
// AVCaptureMovieFileOutput  // expect: capture=AVCaptureMovieFileOutput
// AVAudioEngine  // expect: capture=AVAudioEngine
// AVAudioRecorder  // expect: capture=AVAudioRecorder
// installTap  // expect: capture=installTap
// installTapOnBus  // expect: capture=installTapOnBus
// SCStream  // expect: capture=SCStream
// SCStreamConfiguration  // expect: capture=SCStreamConfiguration
// SCScreenshotManager  // expect: capture=SCScreenshotManager
// SCShareableContent  // expect: capture=SCShareableContent
// CGWindowListCreateImage  // expect: capture=CGWindowListCreateImage
// CGWindowListCopyWindowInfo  // expect: capture=CGWindowListCopyWindowInfo
// CGDisplayCreateImage  // expect: capture=CGDisplayCreateImage
// CGDisplayStreamCreate  // expect: capture=CGDisplayStreamCreate
// CGEventTapCreate  // expect: capture=CGEventTapCreate
// addGlobalMonitorForEvents  // expect: capture=addGlobalMonitorForEvents
// addLocalMonitorForEvents  // expect: capture=addLocalMonitorForEvents
// IOHIDManagerCreate  // expect: capture=IOHIDManagerCreate
// AXUIElementCopyAttributeValue  // expect: capture=AXUIElementCopyAttributeValue
// CNContactFetchRequest  // expect: capture=CNContactFetchRequest
// unifiedContacts  // expect: capture=unifiedContacts
// unifiedContactWithIdentifier  // expect: capture=unifiedContactWithIdentifier
// enumerateContacts  // expect: capture=enumerateContacts
// predicateForEvents  // expect: capture=predicateForEvents
// predicateForReminders  // expect: capture=predicateForReminders
// fetchReminders  // expect: capture=fetchReminders
// calendarItem  // expect: capture=calendarItem
// calendarItemsWithExternalIdentifier  // expect: capture=calendarItemsWithExternalIdentifier
// PHAsset  // expect: capture=PHAsset
// PHAssetCollection  // expect: capture=PHAssetCollection
// PHAssetResource  // expect: capture=PHAssetResource
// PHImageManager  // expect: capture=PHImageManager
// fetchAssets  // expect: capture=fetchAssets
// fetchAssetCollections  // expect: capture=fetchAssetCollections
// requestImage  // expect: capture=requestImage
// NSPasteboard  // expect: capture=NSPasteboard
// Pasteboard  // expect: capture=Pasteboard
// store.events(matching: p)  // expect: capture=.events(matching
// sudo  // expect: tools=sudo
// tccutil  // expect: tools=tccutil
// systemextensionsctl  // expect: tools=systemextensionsctl, spawn=systemextensionsctl
// launchctl  // expect: tools=launchctl, spawn=launchctl
// csrutil  // expect: tools=csrutil
// spctl  // expect: tools=spctl
// pkill  // expect: tools=pkill
// killall  // expect: tools=killall
// es_new_client  // expect: endpoint=es_new_client
// ES_EVENT_TYPE_NOTIFY_EXEC  // expect: endpoint=ES_EVENT_TYPE_NOTIFY_EXEC
// es_message_t  // expect: endpoint=es_message_t
// SMAppService.agent(plistName: p)  // expect: spawn=SMAppService
// AuthorizationExecuteWithPrivileges  // expect: spawn=AuthorizationExecuteWithPrivileges
// Made.self.init()  // expect: value=.self.init
// (Made.self).init()  // expect: value=).init
// made.init()  // expect: value=made.init
// Self.init()  // expect: value=Self.init
