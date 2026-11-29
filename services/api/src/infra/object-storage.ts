import {
  GetObjectCommand,
  HeadBucketCommand,
  PutObjectCommand,
  S3Client,
} from "@aws-sdk/client-s3";
import { err, ok, type Result } from "../types/result.js";

export type ObjectStorageConfig = {
  endpoint: string;
  region: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
};

export type StoredObjectPayload = {
  body: Uint8Array;
  contentType: string;
};

export interface ObjectStorage {
  checkBucket(): Promise<Result<void, string>>;
  putObject(
    key: string,
    body: Uint8Array,
    contentType: string,
  ): Promise<Result<void, string>>;
  getObject(key: string): Promise<Result<StoredObjectPayload, string>>;
}

export class S3ObjectStorage implements ObjectStorage {
  private readonly client: S3Client;
  private readonly bucket: string;

  constructor(config: ObjectStorageConfig) {
    this.bucket = config.bucket;
    this.client = new S3Client({
      endpoint: config.endpoint,
      region: config.region,
      forcePathStyle: true,
      credentials: {
        accessKeyId: config.accessKeyId,
        secretAccessKey: config.secretAccessKey,
      },
    });
  }

  async checkBucket(): Promise<Result<void, string>> {
    try {
      await this.client.send(new HeadBucketCommand({ Bucket: this.bucket }));
      return ok(undefined);
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      return err(message);
    }
  }

  async putObject(
    key: string,
    body: Uint8Array,
    contentType: string,
  ): Promise<Result<void, string>> {
    try {
      await this.client.send(
        new PutObjectCommand({
          Bucket: this.bucket,
          Key: key,
          Body: body,
          ContentType: contentType,
        }),
      );
      return ok(undefined);
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      return err(message);
    }
  }

  async getObject(key: string): Promise<Result<StoredObjectPayload, string>> {
    try {
      const response = await this.client.send(
        new GetObjectCommand({
          Bucket: this.bucket,
          Key: key,
        }),
      );
      if (!response.Body) {
        return err("Objeto sem corpo no armazenamento");
      }
      const bytes = await response.Body.transformToByteArray();
      return ok({
        body: bytes,
        contentType: response.ContentType ?? "application/octet-stream",
      });
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      return err(message);
    }
  }
}
