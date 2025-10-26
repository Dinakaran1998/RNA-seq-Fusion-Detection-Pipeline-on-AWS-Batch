

# RNA-seq Fusion Detection Pipeline on AWS Batch

## Project Overview

This project implements a **bulk RNA-seq pipeline** designed for **gene fusion detection** using **STAR** and **Arriba**. The workflow is fully compatible with **AWS Batch**, **S3**, and **EFS**, allowing scalable, reproducible, and cloud-native execution.

**Key features:**

* STAR-based alignment of paired-end RNA-seq FASTQ files
* Gene fusion detection using Arriba
* Integration with S3 for inputs/outputs
* EFS-mounted reference genome for shared access across compute nodes
* Containerized processes with AWS CLI support for file staging

---

## Table of Contents

* [Pipeline Overview](#pipeline-overview)
* [Required Tools](#required-tools)
* [References & Genome Index](#references--genome-index)
* [Nextflow Configuration](#nextflow-configuration)
* [Docker Images](#docker-images)
* [Running the Pipeline](#running-the-pipeline)
* [Output Structure](#output-structure)
* [Troubleshooting](#troubleshooting)
* [Key Learnings & Best Practices](#key-learnings--best-practices)

---

## Pipeline Overview

### Workflow

1. **STAR Alignment**

   * Align paired-end FASTQ reads to GRCh38 genome
   * Generate sorted BAM files

2. **Fusion Detection (Arriba)**

   * Input: STAR-aligned BAM
   * Reference: GTF, FASTA, blacklist
   * Output: fusion reports

---

## Required Tools

| Tool     | Purpose               |
| -------- | --------------------- |
| STAR     | RNA-seq alignment     |
| Arriba   | Gene fusion detection |
| samtools | BAM handling          |
| AWS CLI  | S3 staging            |

---

## References & Genome Index

### Reference Files

* Genome FASTA: `Homo_sapiens.GRCh38.dna.primary_assembly.fa`
* GTF annotation: `Homo_sapiens.GRCh38.108.gtf`
* Arriba blacklist: `blacklist_hg38_GRCh38_v2.5.0.tsv`

### STAR Genome Index

```bash
mkdir -p /refs/star_index
STAR --runThreadN 8 \
     --runMode genomeGenerate \
     --genomeDir /refs/star_index \
     --genomeFastaFiles Homo_sapiens.GRCh38.dna.primary_assembly.fa \
     --sjdbGTFfile Homo_sapiens.GRCh38.108.gtf \
     --sjdbOverhang 99
```

> Adjust `--sjdbOverhang` to `read_length - 1`. Upload index to EFS:

```bash
sudo mount -t efs fs-0ff9eb0110afda57f:/ /mnt/efs
aws s3 cp s3://your-bucket/star_index/ /mnt/efs/ --recursive
```

---

## Nextflow Configuration

**Profile (`nextflow.config`) for AWS Batch:**

```groovy
profiles {
    awsbatch {
        process {
            executor = 'awsbatch'
            queue = 'nextflow8'
            cpus = 8
            memory = '100.GB'
            time = '4h'
            stageInMode = 'copy'
            stageOutMode = 'copy'
        }

        workDir = 's3://aws-batch-input-bioinformatics/transcriptomics/work'

        params {
            reads     = "s3://aws-batch-input-bioinformatics/transcriptomics/data/*_{1,2}.fastq.gz"
            genome    = "s3://aws-batch-input-bioinformatics/transcriptomics/Homo_sapiens.GRCh38.dna.primary_assembly.fa"
            starIndex = "/mnt/efs/star_index"
            gtf       = "s3://aws-batch-input-bioinformatics/transcriptomics/Homo_sapiens.GRCh38.108.gtf"
            outdir    = "s3://aws-batch-input-bioinformatics/transcriptomics/results/"
            arriba_blacklist = 's3://aws-batch-input-bioinformatics/transcriptomics/blacklist_hg38_GRCh38_v2.5.0.tsv'
        }

        aws { 
            region = 'us-east-1'
            batch { volumes = ['/mnt/efs:/mnt/efs:rw'] }
        }
    }
}
```

---

## Docker Images

* **STAR container**: `star:latest`
  Includes STAR binary, samtools, AWS CLI, and required libraries

* **Arriba container**: `arriba:latest`
  Includes Arriba, Python, AWS CLI

* **Multi-stage builds** used to add AWS CLI to minimal BioContainers while keeping images small

**Build & Push Example:**

```bash
sudo docker build --no-cache -t arriba .
aws ecr create-repository --repository-name arriba --region us-east-1
aws ecr get-login-password --region us-east-1 \
  | docker login --username AWS --password-stdin <aws_account_id>.dkr.ecr.us-east-1.amazonaws.com
docker tag arriba:latest <aws_account_id>.dkr.ecr.us-east-1.amazonaws.com/arriba:latest
docker push <aws_account_id>.dkr.ecr.us-east-1.amazonaws.com/arriba:latest
```

---

## Running the Pipeline

```bash
nextflow run main.nf -profile awsbatch -c rna.config -resume
```

---

## Output Structure

```text
results/
 ├─ star/
 │   ├─ sample1.Aligned.sortedByCoord.out.bam
 │   └─ sample1.Aligned.sortedByCoord.out.bam.bai
 └─ fusion/
     ├─ sample1.arriba_main.tsv
     └─ sample1.arriba_all.tsv
```

---

## Troubleshooting

| Error                     | Cause                       | Fix                                                 |
| ------------------------- | --------------------------- | --------------------------------------------------- |
| `aws: command not found`  | Container lacks AWS CLI     | Use multi-stage Docker image with AWS CLI installed |
| `No space left on device` | Instance storage full       | Use EFS or bigger instance                          |
| `Job Pending`             | Nextflow `cpus` > EC2 vCPUs | Match `process.cpus` to instance type               |
| `Can't stage files`       | EFS not mounted             | Check launch template user data for MIME script     |

---

## Key Learnings & Best Practices

1. **Container Isolation**

   * Processes run inside containers; all dependencies must be inside the image.
   * Include AWS CLI if S3 staging is required.

2. **Multi-Stage Docker Builds**

   * Use a build stage for dependencies, then copy binaries/libraries to final image.
   * Keeps images small and secure.

3. **CPU Resource Management**

   * Ensure Nextflow process CPUs ≤ EC2 vCPUs.
   * Over-requesting CPUs causes jobs to remain pending.

4. **EFS for Large References**

   * Use EFS for shared large reference files (STAR index, genome FASTA).
   * Mount via AWS Batch launch template user-data script.

5. **AWS Batch + Nextflow Tips**

   * Use `stageInMode = copy` and `stageOutMode = copy` for reliable S3 staging.
   * Monitor `.command.log` and `.command.err` files in the work directory for debugging.

---
