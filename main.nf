#!/usr/bin/env nextflow

/*
 * Bulk RNA-seq Nextflow pipeline
 * Detects CNV, SV (limited), and gene fusions
 * AWS Batch ready
 */

nextflow.enable.dsl=2

// ───────────────────────────────────────────────
// PROCESS: STAR Alignment
// ───────────────────────────────────────────────
process STAR_ALIGN {
    container '539323004046.dkr.ecr.us-east-1.amazonaws.com/star:latest'
    tag "${sample_id}"
    publishDir "${params.outdir}/star", mode: 'copy'

    input:
    tuple val(sample_id), path(reads)
    val starIndex

    output:
    tuple val(sample_id), path("${sample_id}.Aligned.sortedByCoord.out.bam"), emit: bam

    script:
    """
    echo "Running STAR alignment for ${sample_id}" >&2

    STAR --runThreadN ${task.cpus}  \
         --genomeDir ${params.starIndex} \
         --readFilesIn ${reads.join(' ')} \
         --readFilesCommand zcat \
         --outFileNamePrefix ${sample_id}. \
         --outSAMtype BAM SortedByCoordinate \
         --chimSegmentMin 10 \
        --chimJunctionOverhangMin 10 \
        --chimOutType WithinBAM SoftClip \
        --alignSJDBoverhangMin 10 \
        --alignMatesGapMax 100000 \
        --alignIntronMax 100000 \
        --outSAMstrandField intronMotif
    """
}


// ───────────────────────────────────────────────
// PROCESS: Gene fusion detection (STAR-Fusion)
// ───────────────────────────────────────────────
process FUSION_CALLING {
    container '539323004046.dkr.ecr.us-east-1.amazonaws.com/arriba:latest'
    tag "${sample_id}"
    publishDir "${params.outdir}/fusion", mode: 'copy'

    input:
    tuple val(sample_id), path(bam)
    path(gtf)
    path(fasta)
    path(arriba_blacklist)

    output:
    path("${sample_id}.arriba_main.tsv")
    path("${sample_id}.arriba_all.tsv")

    script:
    """
    echo "Running Arriba fusion detection on ${bam}" >&2

    # Debug: check if reference files are staged locally
    echo "Checking input files:" >&2
    ls -lh ${bam} ${gtf} ${fasta} ${arriba_blacklist} >&2

    arriba \
      -x ${bam} \
      -o ${sample_id}.arriba_main.tsv \
      -O ${sample_id}.arriba_all.tsv \
      -g ${gtf} \
      -a ${fasta} \
      -b ${arriba_blacklist}
    """
}

// ───────────────────────────────────────────────
// WORKFLOW DEFINITION
// ───────────────────────────────────────────────

workflow {
    read_pairs_ch = Channel.fromFilePairs(params.reads)
    star_index_ch = Channel.value(file(params.starIndex))

    gtf_ch   = Channel.value(file(params.gtf))
    fasta_ch = Channel.value(file(params.genome))
    blacklist_ch = Channel.value(file(params.arriba_blacklist))

    align_out = STAR_ALIGN(read_pairs_ch, star_index_ch)

    FUSION_CALLING(align_out, gtf_ch, fasta_ch, blacklist_ch)
}


