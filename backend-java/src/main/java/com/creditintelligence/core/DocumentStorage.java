package com.creditintelligence.core;

import java.time.Duration;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.HeadObjectRequest;
import software.amazon.awssdk.services.s3.model.GetObjectRequest;
import software.amazon.awssdk.services.s3.model.S3Exception;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;
import software.amazon.awssdk.services.s3.presigner.model.PutObjectPresignRequest;

@Component
class DocumentStorage {
    static final long MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;
    private static final Duration UPLOAD_URL_TTL = Duration.ofMinutes(5);
    private final S3Client s3;
    private final S3Presigner presigner;
    private final String bucket;

    DocumentStorage(S3Client s3, S3Presigner presigner, @Value("${app.s3.bucket:}") String bucket) {
        this.s3 = s3;
        this.presigner = presigner;
        this.bucket = bucket;
    }

    String newKey(UUID proposalId) { return "proposals/" + proposalId + "/document.pdf"; }

    String createUploadUrl(String key) {
        if (bucket.isBlank()) throw new DocumentStorageUnavailableException();
        PutObjectRequest put = PutObjectRequest.builder().bucket(bucket).key(key).contentType("application/pdf").build();
        PutObjectPresignRequest request = PutObjectPresignRequest.builder().signatureDuration(UPLOAD_URL_TTL).putObjectRequest(put).build();
        try {
            return presigner.presignPutObject(request).url().toString();
        } catch (SdkException error) {
            throw new DocumentStorageUnavailableException();
        }
    }

    void verifyUploadedPdf(String key) {
        if (bucket.isBlank()) throw new DocumentStorageUnavailableException();
        try {
            var object = s3.headObject(HeadObjectRequest.builder().bucket(bucket).key(key).build());
            if (object.contentLength() == null || object.contentLength() <= 0 || object.contentLength() > MAX_DOCUMENT_BYTES
                    || !"application/pdf".equalsIgnoreCase(object.contentType())) {
                throw new InvalidDocumentException();
            }
            byte[] signature = s3.getObjectAsBytes(GetObjectRequest.builder().bucket(bucket).key(key).range("bytes=0-4").build()).asByteArray();
            if (signature.length < 5 || signature[0] != '%' || signature[1] != 'P' || signature[2] != 'D'
                    || signature[3] != 'F' || signature[4] != '-') throw new InvalidDocumentException();
        } catch (S3Exception error) {
            if (error.statusCode() == 404 || "NoSuchKey".equals(error.awsErrorDetails() == null ? "" : error.awsErrorDetails().errorCode())) {
                throw new UploadedDocumentMissingException();
            }
            throw new DocumentStorageUnavailableException();
        } catch (SdkException error) {
            throw new DocumentStorageUnavailableException();
        }
    }
}

class InvalidDocumentException extends RuntimeException { }
class UploadedDocumentMissingException extends RuntimeException { }
class DocumentStorageUnavailableException extends RuntimeException { }
