-- Vocabulary template: microbial
--
-- Spec rows for a microbial ecology den: sites and samples, shotgun and
-- amplicon sequencing, assemblies, genomes and MAGs, sets, proteomes, and
-- common external databases. Run once, right after schema.sql, on a new den.
-- A starting point only: every den edits its own vocabulary afterwards.
--
-- Taken from gopheR v0.9's starter den, minus the asv_batch object type
-- (replaced by amplicon), with edge_spec rows written as
-- "child IS edge_type OF parent" (parent_type is the parent).

INSERT INTO object_type (object_type, description) VALUES
  ('study', 'A research project or study'),
  ('site', 'A physical sampling location'),
  ('sample', 'A physical sample collected from a site'),
  ('readset', 'A set of sequencing reads from a sample'),
  ('assembly', 'Assembled sequences from one or more readsets'),
  ('genome', 'A genome, MAG, isolate, or reference sequence'),
  ('set', 'A named collection of objects of the same type'),
  ('amplicon', 'An ASV generation run on a set of samples using a defined primer set'),
  ('proteome', 'Protein catalog and quantification from a protein extract');

INSERT INTO object_subtype (object_type, object_subtype, description) VALUES
  ('amplicon', 'V4', '16S V4 amplicon'),
  ('amplicon', 'V3-V4', '16S V3-V4 amplicon'),
  ('amplicon', 'ITS2', 'ITS2 amplicon (fungi)'),
  ('amplicon', '18S', '18S amplicon'),
  ('amplicon', '16S_FL', '16S full-length amplicon (PacBio/Nanopore)'),
  ('amplicon', 'WANDA', 'SSU rRNA amplicon for arbuscular mycorrhizal fungi'),
  ('assembly', 'metagenome', 'Metagenome assembly'),
  ('assembly', 'genome', 'Single-genome assembly'),
  ('genome', 'MAG', 'Metagenome-assembled genome'),
  ('genome', 'isolate', 'Isolate genome'),
  ('genome', 'reference', 'Reference genome from external source'),
  ('genome', 'SAG', 'Single-amplified genome'),
  ('proteome', 'shotgun', 'Bottom-up shotgun proteomics (tryptic digest, LC-MS/MS)'),
  ('proteome', 'targeted', 'Targeted proteomics measuring specific proteins (SRM/MRM/PRM)'),
  ('proteome', 'top_down', 'Top-down proteomics analyzing intact proteins'),
  ('readset', 'shotgun', 'Shotgun metagenomics (technology in object_result)'),
  ('readset', 'V4', '16S V4 amplicon'),
  ('readset', 'V3-V4', '16S V3-V4 amplicon'),
  ('readset', '16S_FL', '16S full-length amplicon (PacBio/Nanopore)'),
  ('readset', 'ITS2', 'ITS2 amplicon (fungi)'),
  ('readset', '18S', '18S amplicon (legacy)'),
  ('readset', 'WANDA', 'SSU rRNA amplicon for arbuscular mycorrhizal fungi'),
  ('sample', 'dna_extract', 'DNA extracted from a source sample'),
  ('sample', 'rna_extract', 'RNA extracted from a source sample'),
  ('sample', 'protein_extract', 'Protein extracted from a source sample'),
  ('set', 'genome', 'A collection of genomes'),
  ('set', 'readset', 'A collection of readsets'),
  ('set', 'assembly', 'A collection of assemblies');

INSERT INTO edge_spec (parent_type, child_type, edge_type, description) VALUES
  ('site', 'sample', 'collected_from', 'Sample was collected from a site'),
  ('readset', 'assembly', 'assembled_from', 'Assembly was built from readset(s)'),
  ('assembly', 'genome', 'binned_from', 'Genome was binned from an assembly'),
  ('set', 'genome', 'member_of', 'Genome is a member of a set'),
  ('set', 'readset', 'member_of', 'Readset is a member of a set'),
  ('set', 'assembly', 'member_of', 'Assembly is a member of a set'),
  ('assembly', 'readset', 'mapped_to', 'Reads were mapped to this assembly'),
  ('set', 'readset', 'mapped_to', 'Reads were mapped to this set of genomes'),
  ('genome', 'genome', 'dereplicated_to', 'Genome was represented by this genome after dereplication'),
  ('study', 'site', 'studied_in', 'Study includes this site'),
  ('study', 'sample', 'studied_in', 'Study includes this sample'),
  ('readset', 'amplicon', 'inferred_from', 'Amplicon was inferred from these readsets via a denoising pipeline (DADA2, Deblur, etc.)'),
  ('set', 'readset', 'sequenced_in', 'Readset was sequenced in this Illumina run (use with set:readset)'),
  ('readset', 'readset', 'derived_from', 'Readset was split or derived from another readset (e.g. collapsed FASTQ splitting)'),
  ('sample', 'readset', 'sequenced_from', 'Readset was sequenced from this sample'),
  ('sample', 'sample', 'derived_from', 'Sample was derived from another sample (e.g. DNA extract, RNA extract, sub-sample)'),
  ('sample', 'proteome', 'analyzed_from', 'Proteome was analyzed from this protein extract');

INSERT INTO object_result_spec (object_type, key, value_type, unit, description) VALUES
  ('amplicon', 'total_asvs', 'integer', NULL, 'Total ASVs before prevalence filtering'),
  ('amplicon', 'filtered_asvs', 'integer', NULL, 'ASVs retained after prevalence filtering'),
  ('amplicon', 'filter_threshold', 'text', NULL, 'Prevalence filter applied, e.g. 2x2 or 5x5'),
  ('amplicon', 'median_depth', 'numeric', NULL, 'Median per-sample sequencing depth'),
  ('assembly', 'total_length', 'integer', 'bp', 'Total assembly length in bp'),
  ('assembly', 'n_contigs', 'integer', NULL, 'Number of contigs/scaffolds'),
  ('assembly', 'N50', 'integer', 'bp', 'Length (bp) of the shortest contig in the set of longest contigs that together cover ≥50% of total assembly length. This follows the standard bioinformatics convention (N50 = length). WARNING: BBTools stats.sh labels this value as "L" in its N/L50 output — map BBTools L value here, not BBTools N.'),
  ('assembly', 'L50', 'integer', NULL, 'Number of contigs needed to cover ≥50% of total assembly length (standard convention: L50 = count). WARNING: BBTools stats.sh labels this value as "N" in its N/L50 output — map BBTools N value here, not BBTools L.'),
  ('assembly', 'gc_content', 'real', '%', 'GC content as a percentage'),
  ('genome', 'completeness', 'real', '%', 'Genome completeness percentage (e.g. from CheckM)'),
  ('genome', 'contamination', 'real', '%', 'Genome contamination percentage (e.g. from CheckM)'),
  ('genome', 'genome_size', 'integer', 'bp', 'Genome size in bp'),
  ('genome', 'gc_content', 'real', '%', 'GC content as a percentage'),
  ('genome', 'coding_density', 'real', '%', 'Fraction of genome that is coding'),
  ('genome', 'GTDB_taxonomy', 'text', NULL, 'GTDB taxonomy classification string'),
  ('genome', 'NCBI_taxonomy', 'text', NULL, 'NCBI taxonomy classification string'),
  ('genome', 'tRNA_count', 'integer', NULL, 'Number of tRNAs'),
  ('genome', 'rRNA_5S', 'integer', NULL, 'Number of 5S rRNA genes'),
  ('genome', 'rRNA_16S', 'integer', NULL, 'Number of 16S rRNA genes'),
  ('genome', 'rRNA_23S', 'integer', NULL, 'Number of 23S rRNA genes'),
  ('readset', 'read_pairs', 'integer', NULL, 'Number of read pairs'),
  ('readset', 'total_bases', 'integer', 'bp', 'Total sequencing bases'),
  ('readset', 'mean_read_length', 'real', 'bp', 'Mean read length in bp'),
  ('readset', 'q30_percent', 'real', '%', 'Percent of bases with Q30 or higher'),
  ('readset', 'technology', 'text', NULL, 'Sequencing technology: illumina, pacbio, nanopore'),
  ('readset', 'layout', 'text', NULL, 'Library layout: paired_end, single_end, long_read'),
  ('sample', 'pH', 'real', NULL, 'Sample pH'),
  ('sample', 'temperature', 'real', '°C', 'Temperature in Celsius'),
  ('sample', 'depth', 'real', 'm', 'Depth in meters'),
  ('sample', 'latitude', 'real', NULL, 'Latitude in decimal degrees'),
  ('sample', 'longitude', 'real', NULL, 'Longitude in decimal degrees');

INSERT INTO edge_result_spec (edge_type, key, value_type, unit, description) VALUES
  ('mapped_to', 'reads_mapped', 'integer', NULL, 'Number of reads that mapped'),
  ('mapped_to', 'percent_mapped', 'real', '%', 'Percentage of reads that mapped'),
  ('mapped_to', 'mean_coverage', 'real', 'x', 'Mean coverage depth'),
  ('sequenced_in', 'flowcell_id', 'text', NULL, 'Illumina flowcell identifier'),
  ('sequenced_in', 'instrument_id', 'text', NULL, 'Instrument serial number or machine ID'),
  ('sequenced_in', 'lane', 'text', NULL, 'Sequencing lane number');

INSERT INTO object_file_type_spec (object_type, file_role, description) VALUES
  ('amplicon', 'asv_fasta', 'Filtered ASV sequences (FASTA)'),
  ('amplicon', 'abundance_matrix', 'Sample × ASV count table (TSV)'),
  ('amplicon', 'abundance_matrix_raw', 'Unfiltered DADA2 seqtab output (TSV)'),
  ('amplicon', 'phylogenetic_tree', 'Phylogenetic tree of ASV sequences (Newick)'),
  ('amplicon', 'alignment', 'Multiple sequence alignment of ASVs (FASTA)'),
  ('amplicon', 'phyloseq_rds', 'phyloseq object (R RDS)'),
  ('amplicon', 'amplify_provenance', 'amplify provenance JSON'),
  ('amplicon', 'amplify_experiment', 'amplify experiment object (R RDS)'),
  ('assembly', 'assembly_fasta', 'Assembly contigs/scaffolds in FASTA format'),
  ('assembly', 'assembly_graph', 'Assembly graph file'),
  ('genome', 'genome_fasta', 'Genome sequence in FASTA format'),
  ('genome', 'protein_fasta', 'Predicted protein sequences in FASTA format'),
  ('genome', 'annotation_gff', 'Genome annotation in GFF format'),
  ('genome', 'annotation_gbk', 'Genome annotation in GenBank format'),
  ('readset', 'fastq_r1', 'Forward reads FASTQ file'),
  ('readset', 'fastq_r2', 'Reverse reads FASTQ file'),
  ('readset', 'fastq_interleaved', 'Interleaved paired-end FASTQ file'),
  ('readset', 'fastq_unpaired', 'Unpaired reads FASTQ file');

INSERT INTO workflow_file_type_spec (file_role, description) VALUES
  ('bash_script', 'Shell script used to run the workflow'),
  ('slurm_script', 'SLURM job submission script'),
  ('slurm_log', 'SLURM stdout/stderr job log'),
  ('config_file', 'Configuration or parameter file for the tool'),
  ('checkm_output', 'Raw CheckM output file or folder'),
  ('quast_output', 'Raw QUAST output file or folder'),
  ('coverm_output', 'Raw CoverM coverage table'),
  ('gtdbtk_output', 'Raw GTDB-Tk classification output'),
  ('drep_output', 'Raw dRep dereplication output'),
  ('tool_log', 'General tool stdout/stderr log file'),
  ('abundance_matrix', 'Filtered sample × ASV count table (TSV)'),
  ('abundance_matrix_raw', 'Unfiltered DADA2 count table (TSV) — sequences not ingested to asv table'),
  ('phylogenetic_tree', 'Newick tree of filtered ASV sequences');

INSERT INTO external_db (db_name, label, url_pattern) VALUES
  ('SRA', 'NCBI Sequence Read Archive', 'https://www.ncbi.nlm.nih.gov/sra/{accession_id}'),
  ('BioSample', 'NCBI BioSample', 'https://www.ncbi.nlm.nih.gov/biosample/{accession_id}'),
  ('PATRIC', 'BV-BRC / PATRIC', 'https://www.bv-brc.org/view/Genome/{accession_id}'),
  ('NMDC', 'NMDC Data Portal', 'https://data.microbiomedata.org/data/{accession_id}'),
  ('JGI', 'JGI IMG', 'https://img.jgi.doe.gov/cgi-bin/m/main.cgi?section=TaxonDetail&page=taxonDetail&taxon_oid={accession_id}'),
  ('GOLD', 'JGI GOLD', 'https://gold.jgi.doe.gov/biosamples?id={accession_id}'),
  ('GenBank', 'NCBI GenBank', 'https://www.ncbi.nlm.nih.gov/nuccore/{accession_id}');
