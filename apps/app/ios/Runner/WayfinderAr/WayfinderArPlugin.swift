import Flutter
import Foundation

final class WayfinderArPlugin: NSObject, FlutterStreamHandler {
    private static let methodChannelName = "wayfinder/spatial_tracker/methods"
    private static let eventChannelName = "wayfinder/spatial_tracker/events"
    private static let arViewType = "wayfinder/ar_camera_view"

    private let sessionManager = WayfinderArSessionManager()
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?

    static func register(with registry: FlutterPluginRegistry) {
        let instance = WayfinderArPlugin()
        guard let registrar = registry.registrar(forPlugin: "WayfinderArPlugin") else {
            return
        }

        let mChannel = FlutterMethodChannel(
            name: methodChannelName,
            binaryMessenger: registrar.messenger()
        )
        mChannel.setMethodCallHandler(instance.handle)
        instance.methodChannel = mChannel

        let eChannel = FlutterEventChannel(
            name: eventChannelName,
            binaryMessenger: registrar.messenger()
        )
        eChannel.setStreamHandler(instance)
        instance.eventChannel = eChannel

        let viewFactory = WayfinderRealityKitViewFactory(
            sessionManager: instance.sessionManager
        )
        registrar.register(viewFactory, withId: arViewType)

        // Mantem referencia viva no processo iOS junto ao AppDelegate.
        objc_setAssociatedObject(
            registry,
            Unmanaged.passUnretained(instance).toOpaque(),
            instance,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "checkAvailability":
            result(["supported": sessionManager.isSupported])
        case "configureAnchors":
            let args = call.arguments as? [String: Any]
            let anchors = (args?["anchors"] as? [[String: Any]]) ?? []
            sessionManager.configureAnchors(anchors)
            result(nil)
        case "setLookAheadTarget":
            let args = call.arguments as? [String: Any]
            let x = (args?["x"] as? NSNumber)?.doubleValue ?? 0
            let y = (args?["y"] as? NSNumber)?.doubleValue ?? 0
            sessionManager.setLookAheadTarget(x: x, y: y)
            result(nil)
        case "start":
            sessionManager.startSession()
            result(nil)
        case "stop":
            sessionManager.stopSession()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sessionManager.setEventSink(events)
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sessionManager.setEventSink(nil)
        return nil
    }
}
