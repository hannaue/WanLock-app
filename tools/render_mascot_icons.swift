import SwiftUI
import AppKit

@main struct RenderMascotIcons {
    @MainActor static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        for mood in MascotIconMood.allCases {
            let name = mood.iconName ?? "AppIcon"
            let directory = root.appendingPathComponent("Tsumilog/Assets.xcassets/\(name).appiconset")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let artwork = DogFace(tint: Color(red: 0, green: 170.0/255, blue: 1), mood: mood)
                .frame(width: 930, height: 930).padding(47).background(Color.white)
            let renderer = ImageRenderer(content: artwork)
            renderer.scale = 1
            guard let image = renderer.cgImage else { fatalError("Could not render mascot") }
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("Rendered.png"))
            let contents: [String: Any] = ["images": [["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "AppIcon.png"]], "info": ["version": 1, "author": "xcode"]]
            try JSONSerialization.data(withJSONObject: contents).write(to: directory.appendingPathComponent("Contents.json"))
        }
    }
}
