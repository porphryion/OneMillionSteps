import CoreMotion
import Flutter
import HealthKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let healthSteps = HealthSteps()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HealthSteps") {
      healthSteps.register(with: registrar.messenger())
    }
  }
}

/// Reads the step count for lib/steps/health_step_source.dart.
///
/// Apple Health is the record: steps are summed per local day with a
/// statistics query, so an iPhone and an Apple Watch are not counted twice,
/// and steps typed in by hand in the Health app are left out. The iPhone
/// writes its steps to Health minutes late, so the pedometer (Core Motion)
/// also gives today's iPhone steps and tells Dart about every new step while
/// the app is open.
final class HealthSteps {
  private let store = HKHealthStore()
  private let stepCount = HKObjectType.quantityType(forIdentifier: .stepCount)!
  private let pedometer = CMPedometer()
  private var channel: FlutterMethodChannel?

  /// Dart listens for new steps. Updates run only once Motion & Fitness
  /// access is granted, so they never ask for it before `authorize`.
  private var liveWanted = false
  private var liveRunning = false

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "onemillionsteps/health_steps", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "authorize":
        self.authorize(result)
      case "dailySteps":
        let args = call.arguments as? [String: Any]
        guard let since = (args?["since"] as? NSNumber)?.doubleValue else {
          result(FlutterError(code: "bad_arguments", message: "since is missing", details: nil))
          return
        }
        self.dailySteps(since: Date(timeIntervalSince1970: since / 1000), result)
      case "pedometerToday":
        let args = call.arguments as? [String: Any]
        guard let since = (args?["since"] as? NSNumber)?.doubleValue else {
          result(FlutterError(code: "bad_arguments", message: "since is missing", details: nil))
          return
        }
        self.pedometerToday(since: Date(timeIntervalSince1970: since / 1000), result)
      case "startLiveSteps":
        self.liveWanted = true
        self.startLiveIfAllowed()
        result(nil)
      case "stopLiveSteps":
        self.liveWanted = false
        self.stopLive()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  /// Asks for Health read access, then for Motion & Fitness access, once
  /// each. iOS never says whether Health access was granted.
  private func authorize(_ result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result(false)
      return
    }
    store.requestAuthorization(toShare: [], read: [stepCount]) { success, _ in
      self.authorizeMotion {
        self.startLiveIfAllowed()
        result(success)
      }
    }
  }

  /// iOS has no request call for pedometer access: the first query asks.
  /// A tiny query does that here, so the sheet comes right after Health's.
  /// Calls [done] on the main thread.
  private func authorizeMotion(_ done: @escaping () -> Void) {
    guard CMPedometer.isStepCountingAvailable(),
      CMPedometer.authorizationStatus() == .notDetermined
    else {
      DispatchQueue.main.async(execute: done)
      return
    }
    let now = Date()
    pedometer.queryPedometerData(from: now.addingTimeInterval(-60), to: now) { _, _ in
      DispatchQueue.main.async(execute: done)
    }
  }

  private var pedometerAllowed: Bool {
    CMPedometer.isStepCountingAvailable() && CMPedometer.authorizationStatus() == .authorized
  }

  /// The iPhone's own steps today from [since] on, as {"start": ms, "steps": n}
  /// where "start" is today's midnight, or nil without pedometer access.
  private func pedometerToday(since: Date, _ result: @escaping FlutterResult) {
    guard pedometerAllowed else {
      result(nil)
      return
    }
    let now = Date()
    let today = Calendar.current.startOfDay(for: now)
    let from = max(today, since)
    guard from < now else {
      result(nil)
      return
    }
    pedometer.queryPedometerData(from: from, to: now) { data, _ in
      DispatchQueue.main.async {
        guard let data else {
          result(nil)
          return
        }
        let day: [String: Any] = [
          "start": Int64(today.timeIntervalSince1970 * 1000),
          "steps": data.numberOfSteps.intValue,
        ]
        result(day)
      }
    }
  }

  /// Tells Dart about new steps every few seconds while the player walks.
  /// iOS holds the updates while the app is in the background.
  private func startLiveIfAllowed() {
    guard liveWanted, !liveRunning, pedometerAllowed else { return }
    liveRunning = true
    pedometer.startUpdates(from: Date()) { [weak self] data, _ in
      guard data != nil else { return }
      DispatchQueue.main.async {
        self?.channel?.invokeMethod("stepsChanged", arguments: nil)
      }
    }
  }

  private func stopLive() {
    guard liveRunning else { return }
    pedometer.stopUpdates()
    liveRunning = false
  }

  /// Steps per local day from [since] on, as [{"start": ms, "steps": n}].
  /// "start" is the day's midnight; the first day counts only from [since].
  private func dailySteps(since: Date, _ result: @escaping FlutterResult) {
    guard HKHealthStore.isHealthDataAvailable() else {
      result([])
      return
    }
    let anchor = Calendar.current.startOfDay(for: since)
    let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
      HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate),
      // Samples without the key are kept; only hand-typed ones are left out.
      NSPredicate(format: "metadata.%K != YES", HKMetadataKeyWasUserEntered),
    ])
    let query = HKStatisticsCollectionQuery(
      quantityType: stepCount,
      quantitySamplePredicate: predicate,
      options: .cumulativeSum,
      anchorDate: anchor,
      intervalComponents: DateComponents(day: 1))
    query.initialResultsHandler = { _, collection, error in
      guard let collection else {
        let message = error?.localizedDescription ?? "no results"
        DispatchQueue.main.async {
          result(FlutterError(code: "query_failed", message: message, details: nil))
        }
        return
      }
      var days: [[String: Any]] = []
      collection.enumerateStatistics(from: anchor, to: Date()) { statistics, _ in
        guard let sum = statistics.sumQuantity() else { return }
        days.append([
          "start": Int64(statistics.startDate.timeIntervalSince1970 * 1000),
          "steps": Int(sum.doubleValue(for: .count()).rounded()),
        ])
      }
      DispatchQueue.main.async { result(days) }
    }
    store.execute(query)
  }
}
