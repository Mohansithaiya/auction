package com.example.bidverse.Service;

import com.example.bidverse.Security.AuthenticatedUser;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.model.S3Exception;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.UUID;

@Service
public class ProductImageStorage {
    public static final int MAX_BYTES = 2 * 1024 * 1024;
    private static final Map<String, String> EXTENSIONS = Map.of(
            "image/jpeg", "jpg", "image/png", "png", "image/webp", "webp", "image/gif", "gif");
    private final String bucket;
    private final String region;
    private final S3Client s3;

    @Autowired
    public ProductImageStorage(@Value("${AWS_S3_BUCKET:}") String bucket,
                               @Value("${AWS_REGION:us-east-1}") String region) {
        this(bucket, region, bucket.isBlank() ? null : S3Client.builder().region(software.amazon.awssdk.regions.Region.of(region)).build());
    }

    ProductImageStorage(String bucket, String region, S3Client s3) {
        this.bucket = bucket.trim();
        this.region = region.trim();
        this.s3 = s3;
    }

    public String upload(AuthenticatedUser seller, MultipartFile file) {
        if (seller == null || !seller.hasRole("seller") || seller.userId() == null) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Only signed-in sellers can upload product images.");
        }
        if (file == null || file.isEmpty()) throw badFile("Choose an image to upload.");
        if (file.getSize() > MAX_BYTES) {
            throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE, "Image must be 2 MB or smaller.");
        }
        String extension = EXTENSIONS.get(file.getContentType() == null ? "" : file.getContentType());
        if (extension == null) throw badFile("Use a PNG, JPG, WEBP, or GIF image.");
        validateConfiguration();

        try {
            byte[] bytes = file.getBytes();
            if (bytes.length > MAX_BYTES) throw badFile("Image must be 2 MB or smaller.");
            if (!matchesSignature(extension, bytes)) throw badFile("The file contents do not match the selected image format.");
            String objectKey = "seller-" + seller.userId() + "/" + UUID.randomUUID() + "." + extension;
            PutObjectRequest request = PutObjectRequest.builder()
                    .bucket(bucket)
                    .key(objectKey)
                    .contentType(file.getContentType())
                    .build();
            s3.putObject(request, RequestBody.fromBytes(bytes));
            return "https://" + bucket + ".s3." + region + ".amazonaws.com/" + objectKey;
        } catch (IOException exception) {
            throw new ResponseStatusException(HttpStatus.BAD_GATEWAY, "Unable to read the uploaded file. Please try again.");
        } catch (S3Exception exception) {
            throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,
                    "Image storage rejected the upload. Check the backend AWS_S3_BUCKET, AWS_REGION, and the ECS task's S3 permissions.");
        }
    }

    private void validateConfiguration() {
        if (bucket.isBlank() || s3 == null) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "Image uploads are not configured on the backend. Set AWS_S3_BUCKET and AWS_REGION, then restart the backend. You can still paste an existing public image URL.");
        }
    }

    private static boolean matchesSignature(String extension, byte[] bytes) {
        if (bytes.length < 12) return false;
        return switch (extension) {
            case "jpg" -> (bytes[0] & 255) == 255 && (bytes[1] & 255) == 216 && (bytes[2] & 255) == 255;
            case "png" -> (bytes[0] & 255) == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71
                    && bytes[4] == 13 && bytes[5] == 10 && bytes[6] == 26 && bytes[7] == 10;
            case "gif" -> new String(bytes, 0, 6, StandardCharsets.US_ASCII).matches("GIF8[79]a");
            case "webp" -> new String(bytes, 0, 4, StandardCharsets.US_ASCII).equals("RIFF")
                    && new String(bytes, 8, 4, StandardCharsets.US_ASCII).equals("WEBP");
            default -> false;
        };
    }

    private static ResponseStatusException badFile(String message) { return new ResponseStatusException(HttpStatus.BAD_REQUEST, message); }
}
