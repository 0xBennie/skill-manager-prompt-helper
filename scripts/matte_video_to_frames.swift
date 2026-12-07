import Foundation
import AppKit
import Vision
import CoreImage

// Usage: swiftc -O matte_video_to_frames.swift -o matte_frames && ./matte_frames <in_dir> <out_dir>
let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: matte_frames <in_frames_dir> <out_alpha_dir>\n", stderr)
    exit(1)
}

let inDir = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])
let fm = FileManager.default
try? fm.createDirectory(at: outDir, withIntermediateDirectories: true)

let files = (try? fm.contentsOfDirectory(at: inDir, includingPropertiesForKeys: nil))?
    .filter { $0.pathExtension.lowercased() == "png" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []

guard !files.isEmpty else {
    fputs("No PNG frames found in \(inDir.path)\n", stderr)
    exit(2)
}

let ciContext = CIContext(options: [.useSoftwareRenderer: false])
let targetSize = 360

var okCount = 0
for (idx, fileURL) in files.enumerated() {
    autoreleasepool {
        guard let ciInput = CIImage(contentsOf: fileURL) else { return }
        let req = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: ciInput, options: [:])
        do {
            try handler.perform([req])
            guard let res = req.results?.first else { return }
            let maskBuf = try res.generateScaledMaskForImage(forInstances: res.allInstances, from: handler)
            let ciMask = CIImage(cvPixelBuffer: maskBuf)

            guard let blend = CIFilter(name: "CIBlendWithMask") else { return }
            blend.setValue(ciInput, forKey: kCIInputImageKey)
            blend.setValue(CIImage.empty(), forKey: kCIInputBackgroundImageKey)
            blend.setValue(ciMask, forKey: kCIInputMaskImageKey)

            guard let matted = blend.outputImage else { return }

            // Scale down smoothly to 360x360 Retina sprite frame
            let scale = CGFloat(targetSize) / max(ciInput.extent.width, ciInput.extent.height)
            let scaled = matted.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let rect = CGRect(x: 0, y: 0, width: targetSize, height: targetSize)

            guard let cgImg = ciContext.createCGImage(scaled, from: rect) else { return }
            let rep = NSBitmapImageRep(cgImage: cgImg)
            guard let pngData = rep.representation(using: .png, properties: [:]) else { return }
            let outName = String(format: "loop_%03d.png", idx)
            try pngData.write(to: outDir.appendingPathComponent(outName))
            okCount += 1
        } catch {
            fputs("Frame \(idx) matte error: \(error)\n", stderr)
        }
    }
}

print("MATTED_OK \(okCount)/\(files.count) -> \(outDir.path)")
