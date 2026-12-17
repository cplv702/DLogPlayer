import Foundation
import AVFoundation
import CoreMedia

struct VideoAssetInfo: Equatable {
    let filename: String
    let durationSeconds: Double
    let width: Int
    let height: Int
    let frameRate: Double
    let codecName: String
    let is10Bit: Bool
    let colorTransfer: String?
    let colorPrimaries: String?

    var resolutionLabel: String {
        if width >= 3840 || height >= 2160 {
            return "4K (\(width)×\(height))"
        } else if width >= 2688 {
            return "2.7K (\(width)×\(height))"
        }
        return "\(width)×\(height)"
    }

    var bitDepthLabel: String {
        is10Bit ? "10-bit" : "8-bit"
    }

    var fpsLabel: String {
        if abs(frameRate - round(frameRate)) < 0.05 {
            return "\(Int(round(frameRate))) fps"
        }
        return String(format: "%.2f fps", frameRate)
    }

    static func inspect(asset: AVAsset, filename: String) async -> VideoAssetInfo {
        let duration = (try? await asset.load(.duration)) ?? .zero
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []

        guard let track = tracks.first else {
            return VideoAssetInfo(
                filename: filename,
                durationSeconds: CMTimeGetSeconds(duration),
                width: 1920,
                height: 1080,
                frameRate: 30,
                codecName: "Video",
                is10Bit: false,
                colorTransfer: nil,
                colorPrimaries: nil
            )
        }

        let naturalSize = (try? await track.load(.naturalSize)) ?? CGSize(width: 1920, height: 1080)
        let preferredTransform = (try? await track.load(.preferredTransform)) ?? .identity
        let transformedSize = naturalSize.applying(preferredTransform)
        let width = Int(abs(transformedSize.width).rounded())
        let height = Int(abs(transformedSize.height).rounded())
        let nominalFPS = Double((try? await track.load(.nominalFrameRate)) ?? 30)
        let formatDescriptions = (try? await track.load(.formatDescriptions)) ?? []

        var codecName = "H.264"
        var is10Bit = false
        var colorTransfer: String?
        var colorPrimaries: String?

        if let desc = formatDescriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(desc)
            codecName = fourCCString(subType)

            if let extensions = CMFormatDescriptionGetExtensions(desc) as? [String: Any] {
                if let bits = extensions[kCMFormatDescriptionExtension_BitsPerComponent as String] as? Int, bits >= 10 {
                    is10Bit = true
                }
                if let depth = extensions[kCMFormatDescriptionExtension_Depth as String] as? Int, depth >= 30 {
                    is10Bit = true
                }
                if let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String {
                    colorTransfer = transfer
                }
                if let primaries = extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String {
                    colorPrimaries = primaries
                }
                // Check HEVC Main10 / ProRes 422 10-bit profiles via avcC/hvcC or FourCC
                if subType == kCMVideoCodecType_AppleProRes422 ||
                   subType == kCMVideoCodecType_AppleProRes422HQ ||
                   subType == kCMVideoCodecType_AppleProRes422LT ||
                   subType == kCMVideoCodecType_AppleProRes422Proxy ||
                   subType == kCMVideoCodecType_AppleProRes4444 ||
                   subType == kCMVideoCodecType_AppleProRes4444XQ {
                    is10Bit = true
                    codecName = "ProRes"
                } else if subType == kCMVideoCodecType_HEVC {
                    codecName = "HEVC"
                    if let atoms = extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String: Any],
                       let hvcC = atoms["hvcC"] as? Data, hvcC.count > 1 {
                        // general_profile_idc is in the lower 5 bits of byte 1 of hvcC configuration record;
                        // Main 10 profile_idc == 2
                        let profileIDC = hvcC[1] & 0x1F
                        if profileIDC == 2 || profileIDC == 4 {
                            is10Bit = true
                        }
                    }
                } else if subType == kCMVideoCodecType_H264 {
                    codecName = "H.264"
                }
            }
        }

        return VideoAssetInfo(
            filename: filename,
            durationSeconds: max(0, CMTimeGetSeconds(duration)),
            width: max(1, width),
            height: max(1, height),
            frameRate: max(1, nominalFPS),
            codecName: codecName,
            is10Bit: is10Bit,
            colorTransfer: colorTransfer,
            colorPrimaries: colorPrimaries
        )
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let str = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
        return str.isEmpty ? "Video" : str
    }
}
