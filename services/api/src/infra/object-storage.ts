import { HeadBucketCommand, S3Client } from "@aws-sdk/client-s3";
import { err, ok, type Result } from "../types/result.js";

export type ObjectStorageConfig = {
  endpoint: string;
  region: string;
  bucket: string;
  accessKeyId: string;
  secretAccessKey: string;
};

export interface ObjectStorage {
  checkBucket(): Promise<Result<void, string>>;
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
}
