package com.creditintelligence.core;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.Bean;
import org.springframework.scheduling.annotation.EnableScheduling;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.DefaultCredentialsProvider;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;
import java.net.URI;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;

@SpringBootApplication
@EnableScheduling
public class CreditCoreApplication {
    public static void main(String[] args) { SpringApplication.run(CreditCoreApplication.class, args); }
    @Bean ProposalService proposalService() { return new ProposalService(); }
    @Bean
    SqsClient sqsClient(
            @org.springframework.beans.factory.annotation.Value("${app.sqs.endpoint:}") String endpoint,
            @org.springframework.beans.factory.annotation.Value("${app.aws.region:us-east-2}") String region) {
        var builder = SqsClient.builder().region(Region.of(region));
        if (!endpoint.isBlank()) {
            return builder.endpointOverride(URI.create(endpoint))
                    .credentialsProvider(StaticCredentialsProvider.create(AwsBasicCredentials.create("test", "test"))).build();
        }
        return builder.credentialsProvider(DefaultCredentialsProvider.create()).build();
    }
    @Bean
    S3Client s3Client(
            @org.springframework.beans.factory.annotation.Value("${app.s3.endpoint:}") String endpoint,
            @org.springframework.beans.factory.annotation.Value("${app.aws.region:us-east-2}") String region) {
        var builder = S3Client.builder().region(Region.of(region));
        if (!endpoint.isBlank()) {
            return builder.endpointOverride(URI.create(endpoint)).forcePathStyle(true)
                    .credentialsProvider(StaticCredentialsProvider.create(AwsBasicCredentials.create("test", "test"))).build();
        }
        return builder.credentialsProvider(DefaultCredentialsProvider.create()).build();
    }
    @Bean
    S3Presigner s3Presigner(@org.springframework.beans.factory.annotation.Value("${app.aws.region:us-east-2}") String region,
                            @org.springframework.beans.factory.annotation.Value("${app.s3.endpoint:}") String endpoint) {
        var builder = S3Presigner.builder().region(Region.of(region)).credentialsProvider(DefaultCredentialsProvider.create());
        if (!endpoint.isBlank()) builder.endpointOverride(URI.create(endpoint))
                .credentialsProvider(StaticCredentialsProvider.create(AwsBasicCredentials.create("test", "test")))
                .serviceConfiguration(software.amazon.awssdk.services.s3.S3Configuration.builder().pathStyleAccessEnabled(true).build());
        return builder.build();
    }
}
