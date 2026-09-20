package com.example.bidverse.Service;

import com.example.bidverse.Security.AuthenticatedUser;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.web.server.ResponseStatusException;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.model.PutObjectResponse;
import software.amazon.awssdk.services.s3.model.S3Exception;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class ProductImageStorageTest {
    private final S3Client s3 = mock(S3Client.class);
    private final ProductImageStorage storage = new ProductImageStorage("bidverse-product-images", "us-east-1", s3);
    private final AuthenticatedUser seller = new AuthenticatedUser(22L, "seller", "seller@example.com");
    private MockMultipartFile image() {
        return new MockMultipartFile("file", "../../seller-99/photo.png", "image/png",
                new byte[]{(byte)137,80,78,71,13,10,26,10,0,0,0,0});
    }

    @Test
    void uploadUsesAuthenticatedSellerAndReturnsPublicUrl() {
        when(s3.putObject(any(PutObjectRequest.class), any(RequestBody.class)))
                .thenReturn(PutObjectResponse.builder().build());
        String result = storage.upload(seller, image());
        assertTrue(result.startsWith("https://bidverse-product-images.s3.us-east-1.amazonaws.com/seller-22/"));
        assertTrue(result.endsWith(".png"));
        assertFalse(result.contains("seller-99"));
        var request = org.mockito.ArgumentCaptor.forClass(PutObjectRequest.class);
        verify(s3).putObject(request.capture(), any(RequestBody.class));
        assertEquals("bidverse-product-images", request.getValue().bucket());
        assertTrue(request.getValue().key().startsWith("seller-22/"));
    }

    @Test
    void missingConfigurationIsActionableWithoutContactingStorage() {
        var unconfigured = new ProductImageStorage("", "us-east-1", null);
        var error = assertThrows(ResponseStatusException.class, () -> unconfigured.upload(seller, image()));
        assertEquals(HttpStatus.SERVICE_UNAVAILABLE, error.getStatusCode());
        assertTrue(error.getReason().contains("AWS_S3_BUCKET"));
        verifyNoInteractions(s3);
    }

    @Test
    void anonymousAndNonSellerCannotUpload() {
        for (var role : new String[]{"buyer", "host"}) {
            assertEquals(HttpStatus.FORBIDDEN, assertThrows(ResponseStatusException.class, () ->
                    storage.upload(new AuthenticatedUser(1L, role, "test@example.com"), image())).getStatusCode());
        }
        assertThrows(ResponseStatusException.class, () -> storage.upload(null, image()));
        verifyNoInteractions(s3);
    }

    @Test
    void oversizedEmptyAndSpoofedImagesAreRejected() {
        var oversized = new MockMultipartFile("file", "big.png", "image/png", new byte[ProductImageStorage.MAX_BYTES + 1]);
        assertEquals(HttpStatus.PAYLOAD_TOO_LARGE, assertThrows(ResponseStatusException.class, () -> storage.upload(seller, oversized)).getStatusCode());
        var spoof = new MockMultipartFile("file", "fake.png", "image/png", "<script>bad data</script>".getBytes());
        assertThrows(ResponseStatusException.class, () -> storage.upload(seller, spoof));
        var svg = new MockMultipartFile("file", "image.svg", "image/svg+xml", "<svg/>".getBytes());
        assertThrows(ResponseStatusException.class, () -> storage.upload(seller, svg));
        assertThrows(ResponseStatusException.class, () -> storage.upload(seller, new MockMultipartFile("file", new byte[0])));
        verifyNoInteractions(s3);
    }

    @Test
    void storageFailureDoesNotLeakSecretsOrClaimSuccess() {
        when(s3.putObject(any(PutObjectRequest.class), any(RequestBody.class)))
                .thenThrow((S3Exception) S3Exception.builder().message("sensitive upstream detail").statusCode(400).build());
        var error = assertThrows(ResponseStatusException.class, () -> storage.upload(seller, image()));
        assertEquals(HttpStatus.BAD_GATEWAY, error.getStatusCode());
        assertFalse(error.getReason().contains("sensitive"));
    }
}
