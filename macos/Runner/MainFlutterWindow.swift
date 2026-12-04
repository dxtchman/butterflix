import Cocoa
import FlutterMacOS
import OpenGL.GL
import OpenGL.GL3

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "butterflix/device",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "hardwareVideo":
        result(MainFlutterWindow.hasAcceleratedOpenGL())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  /// media_kit draws video through an accelerated OpenGL 3.2 context and
  /// crashes when macOS can't give it one (a Mac virtual machine without GPU
  /// acceleration). Asking for the same context first lets the app fall
  /// back to software rendering instead.
  static func hasAcceleratedOpenGL() -> Bool {
    // The attributes media_kit_video's OpenGLHelpers.createPixelFormat uses.
    let attributes: [CGLPixelFormatAttribute] = [
      kCGLPFAOpenGLProfile,
      CGLPixelFormatAttribute(kCGLOGLPVersion_3_2_Core.rawValue),
      kCGLPFAAccelerated,
      kCGLPFADoubleBuffer,
      kCGLPFAColorSize, _CGLPixelFormatAttribute(rawValue: 64),
      kCGLPFAColorFloat,
      kCGLPFABackingStore,
      kCGLPFAAllowOfflineRenderers,
      kCGLPFASupportsAutomaticGraphicsSwitching,
      _CGLPixelFormatAttribute(rawValue: 0),
    ]
    var count: GLint = 0
    var pixelFormat: CGLPixelFormatObj?
    guard CGLChoosePixelFormat(attributes, &pixelFormat, &count) == kCGLNoError,
      let format = pixelFormat
    else { return false }
    defer { CGLReleasePixelFormat(format) }
    var context: CGLContextObj?
    guard CGLCreateContext(format, nil, &context) == kCGLNoError, let ctx = context else {
      return false
    }
    CGLReleaseContext(ctx)
    return true
  }
}
