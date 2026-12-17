import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

/// SNSシェア画像生成（QRコード生成・App Store導線URL）ヘルパー
enum ShareCardHelper {
    /// App Store 公開ページURL
    static let appStoreURLString = "https://apps.apple.com/app/id6840567947"

    private static let context = CIContext()

    /// 指定文字列から鮮明なQRコード画像を生成する
    static func generateQRCode(from string: String = appStoreURLString, size: CGFloat = 120) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scaleX = size / extent.width
        let scaleY = size / extent.height
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
