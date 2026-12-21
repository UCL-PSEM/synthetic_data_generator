###############################################################################
# Script for Creating a Synthetic Dataset from Pre-Existing Data.

# Based on guidelines from Major-Smith et al. 2024 Wellcome Open Res 9:57.

# Does the following:

# Takes a list of raw variables that an approved user has in their existing dataset
# Synthesises replacements with synthpop
# Runs checks to ensure no identifiable data carried over
# Creates histograms and calculates S_pSMEs to check comparability
# Saves new data as R/Stata/CSV files that theoretically should preserve structure.

# Some parts may need modification depending on what variables are included for
# synthesis so adjust as appropriate.

# Handles numeric, categorical, date and short text (category) variables.
# Free text and other text with many different values is refused, because
# synthpop would copy real participants' text into the synthetic data.

# No ID variables should be included; instead meaningless IDs are created and inserted.
###############################################################################

## ---- Settings ---------------------------------------------------------------

# User Inputs

test_n <- XXXX      # change to number of rows to use on large datasets; set to NULL to use everything

input_file  <- "path/to/dir/filename.ext" # change to input path, filename must contain extension
output_dir  <- "path/to/dir" # change to output path
output_file <- "filename" # choose filename for synthetic datasets once created

keep_as_is <- c()   # include variables to be copied unchanged and not synthesised (e.g. study visit if longitudinal)
keep_negatives      <- c() # list any variables that have negative values so not dropped as missing e.g. c(deltas, z scores)
negative_to_missing <- TRUE # set to FALSE if you want to leave all negative values as they are

# Raw variables 

covariates <- c("var1", "var2", "var3") # keep in order covariates, exposures, outcomes as helps modelling 
exposures   <- c("var4", "var5", "var6") 
outcomes   <- c("var7", "var8", "var9")

vars <- c(keep_as_is, covariates, exposures, outcomes)

# Dates 

# Stata and R date variables are found automatically
# Dates in a CSV file are read as text, so list them here with their format (e.g. "%Y-%m-%d" for 2014-03-27, "%d/%m/%Y" for 27/03/2014)

csv_date_vars <- c()
csv_date_format <- "%Y-%m-%d"

# Text
# Text variables with up to this many different values (e.g. "Male"/ "Female", region names) are synthesised as categories
# Text with more values (free text, codes unique to people) stops the script

max_text_levels <- 20

# Set seed for reproducability

seed        <- 13327

## ---- Packages -----------------------------------------------------------------

# Check available otherwise install

for (p in c("synthpop", "haven"))
  if (!requireNamespace(p, quietly = TRUE)) install.packages(p)
library(synthpop)
library(haven)

# Check there is also a directory to output to otherwise create

dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)


## ---- Read the real data (only the variables listed above; no IDs) -------------------

# Works with Stata (.dta), R (.rds or .RData/.rda) and CSV (.csv) files.

# The file type is taken from the end of input_file.

file_type <- tolower(tools::file_ext(input_file))

if (file_type == "dta") {
  real_data <- read_dta(input_file, col_select = tidyselect::any_of(vars))
  
} else if (file_type == "rds") {
  real_data <- readRDS(input_file)
  
} else if (file_type %in% c("rdata", "rda")) {
  loaded    <- load(input_file)              # names of the objects in the file
  real_data <- get(loaded[1])                # uses the first one: change if needed
  if (length(loaded) > 1) cat("RData file holds", length(loaded),
                              "objects; using:", loaded[1], "\n")
  
} else if (file_type == "csv") {
  real_data <- read.csv(input_file, check.names = FALSE)   # keep names exactly as in file
  
} else stop("input_file must end in .dta, .rds, .RData, .rda or .csv")

real_data <- as.data.frame(real_data)
not_found <- setdiff(vars, names(real_data))
if (length(not_found))
  stop("Listed for synthesis but not in the data: ",
       paste(not_found, collapse = ", "))
real_data <- real_data[vars]                 # keep only the listed variables, in order

if (!is.null(test_n) && nrow(real_data) > test_n) {
  set.seed(seed)
  real_data <- real_data[sort(sample(nrow(real_data), test_n)), , drop = FALSE]
  rownames(real_data) <- NULL
  cat("TEST RUN: using a random", test_n, "rows\n")
}

cat("real data:", nrow(real_data), "rows,", ncol(real_data), "variables\n")
if (length(vars) >= 50) cat("[G2] 50+ variables: needs a justification for this many.\n")

## ---- Prepare real data so it is numeric only -------------------

# Synthpop needs plain numbers, so modify dates and text, store labels to replace later, and keep just the codes.

# Dates: CSV dates arrive as text, so if necessary turn the listed ones into real dates first.
for (v in csv_date_vars)
  real_data[[v]] <- as.Date(real_data[[v]], format = csv_date_format)

# Then turn every date into a number (days since 1 Jan 1970) for synthesis,
# Remember which variables they were so they can be turned back at the end.
# Date-times are kept to the day only.
date_vars <- vars[sapply(real_data, function(x) inherits(x, c("Date", "POSIXt")))]
for (v in date_vars) {
  lab <- attr(real_data[[v]], "label", exact = TRUE)
  real_data[[v]] <- as.numeric(as.Date(real_data[[v]]))
  attr(real_data[[v]], "label") <- lab
}
if (length(date_vars)) cat("Date variables:", paste(date_vars, collapse = ", "), "\n")

# Text: blank text counts as missing. Short text (few different values) becomes
# a factor, which the next step turns into codes + value labels. Text with many
# different values is free text or ID-like: synthpop would copy real people's
# text into the synthetic data, so stop.
is_text <- vars[sapply(real_data, is.character)]
for (v in is_text) real_data[[v]][trimws(real_data[[v]]) == ""] <- NA
too_many <- is_text[vapply(real_data[is_text], function(x) length(unique(na.omit(x))) > max_text_levels, logical(1))]
if (length(too_many))
  stop("Text variables with more than ", max_text_levels, " different values ",
       "(free text or ID-like) - remove them or group them first ",
       "(if they are dates in a CSV, list them in csv_date_vars): ",
       paste(too_many, collapse = ", "))
for (v in is_text) {
  lab <- attr(real_data[[v]], "label", exact = TRUE)
  real_data[[v]] <- factor(real_data[[v]])
  attr(real_data[[v]], "label") <- lab
}
if (length(is_text)) cat("Text variables synthesised as categories:", paste(is_text, collapse = ", "), "\n")

# R - factors (categories stored as text names) have no numeric codes.
# Give each one codes 1, 2, 3, etc and keep the names as value labels
# It should then go through the rest of the script like a labelled Stata variable.

for (v in vars) if (is.factor(real_data[[v]])) {
  lab <- attr(real_data[[v]], "label", exact = TRUE)
  lv  <- levels(real_data[[v]])
  real_data[[v]] <- labelled(as.numeric(real_data[[v]]),
                             labels = setNames(seq_along(lv), lv))
  attr(real_data[[v]], "label") <- lab
}

# Anything still not a number at this point can't be handled so kill script

not_num <- vars[!sapply(real_data, function(x) is.numeric(zap_labels(x)))]
if (length(not_num))
  stop("Variables of a type this script can't handle: ", paste(not_num, collapse = ", "))

# For Stata, keep the variable and value labels so they can be put back afterwards

var_labels   <- lapply(real_data, attr, "label",  exact = TRUE)
value_labels <- lapply(real_data, attr, "labels", exact = TRUE)

data_no_labels <- as.data.frame(lapply(real_data, function(x) as.numeric(zap_labels(x))))


## ---- Negative missing-value codes -> missing --------------------------------

# Cohort studies commonly store reasons for missingness as negative codes (-1, -10, -9999 ...). 
# Set them all to plain missing to simplify synthesis, otherwise it affects some variables pretty badly.
# If you have a variable where negative values are REAL values (e.g. z-scores,
# change scores), list in keep_negatives so they are left alone.
# Dates are always left alone even though dates before 1970 are negative numbers here.


bad_keep <- setdiff(keep_negatives, vars)
if (length(bad_keep))
  stop("keep_negatives lists variables not included for synthesis: ",
       paste(bad_keep, collapse = ", "))

if (negative_to_missing) {
  fix   <- setdiff(vars, c(keep_negatives, date_vars))
  n_neg <- vapply(data_no_labels[fix], function(x) sum(x < 0, na.rm = TRUE), numeric(1))
  cat("Negative codes set to missing (count per variable):\n")
  print(n_neg[n_neg > 0])
  for (v in fix) data_no_labels[[v]][data_no_labels[[v]] < 0] <- NA
  # drop value labels for the negative codes, as those codes no longer exist
  for (v in fix) if (!is.null(value_labels[[v]])) {
    value_labels[[v]] <- value_labels[[v]][value_labels[[v]] >= 0]
    if (!length(value_labels[[v]])) value_labels[v] <- list(NULL)
  }
  if (length(keep_negatives))
    cat("Negative values kept as real values in:", paste(keep_negatives, collapse = ", "), "\n")
}

# Many variables are stored as numbers but are really categories
# (e.g. region: 1 = North, 2 = South, 3 = East). If left as numbers,
# synthpop treats them as amounts (as if 3 were "more" than 2), and it
# handles their missing values poorly.
# So any variable with 15 or fewer different values is synthesised as a
# category, with "missing" as a category of its own. Afterwards they are
# turned back into the same number codes, so the saved file matches the original.

max_codes <- 15     # variables with <= 15 distinct values count as coded
coded <- vars[sapply(data_no_labels[vars], function(x) length(unique(na.omit(x))) <= max_codes)]
# text variables are always categories, however many values they have
coded <- union(coded, is_text)
cat("Synthesised as categories:", paste(coded, collapse = ", "), "\n")
for (v in coded) data_no_labels[[v]] <- addNA(factor(data_no_labels[[v]]), ifany = TRUE)
back_to_numbers <- function(d) {
  for (v in coded) d[[v]] <- as.numeric(as.character(d[[v]]))   # NA level -> NA
  d
}


## ---- Synthesise data---------------------------------------------------------

# Include Options(warn = 1) + print.flag = TRUE to show any warning next to a
# variable being synthesised as it happens.

options(warn = 1)
meth <- ifelse(vars %in% keep_as_is, "", "cart")
synth <- syn(data_no_labels, method = meth, visit.sequence = vars, seed = seed,
             print.flag = TRUE)
cat("Synthetic data:", nrow(synth$syn), "rows\n")


## ---- Check 1: Replicated Uniques --------------------------

print(replicated.uniques(synth, data_no_labels))
synth <- sdc(synth, data_no_labels, rm.replicated.uniques = TRUE)


## ---- Check 2: Manual check for real people copied into the synthetic data ---

## (counts only - no participant rows are printed)

key <- function(d) do.call(paste, c(lapply(d, as.character), sep = "|"))
real_data_unique <- data_no_labels[!(duplicated(data_no_labels) | duplicated(data_no_labels, fromLast = TRUE)), ]

# sdc() only removes rows that are unique in BOTH datasets. A real unique
# person can still appear if the synthetic data holds 2+ copies of the same row
# I think this might be for people with almost all missing data except maybe a few things like sex
# This therefore removes every synthetic row identical to a unique real row as well.

copied <- key(synth$syn) %in% key(real_data_unique)
cat("Further synthetic rows identical to a unique real participant:", sum(copied), "\n")
if (any(copied)) {
  cat("Number of non-missing variables in those rows (of", length(vars), "):\n")
  print(table(rowSums(!is.na(synth$syn[copied, ]))))
  synth$syn <- synth$syn[!copied, ]
  cat("Removed. Final synthetic n =", nrow(synth$syn), "\n")
}

n_match <- sum(key(synth$syn) %in% key(real_data_unique))
cat("Synthetic rows identical to a unique real participant:", n_match, "(should be 0)\n")
if (n_match > 0) stop("real participants copied into the synthetic data - do NOT release.")


## ---- Check 3: Compare distributions of real data vs synthetic  -------------

# A rare code in the real data (e.g. a category that has only a single response)
# may not appear in the synthetic data at all. Give synthetic categories the same
# full set of levels (empty ones get a count of 0) so compare() can line the tables up.

for (v in coded)
  synth$syn[[v]] <- factor(as.character(synth$syn[[v]]),
                           levels = levels(data_no_labels[[v]]), exclude = NULL)
missing_codes <- Filter(length, lapply(setNames(coded, coded), function(v)
  setdiff(levels(data_no_labels[[v]]), as.character(unique(synth$syn[[v]])))))
if (length(missing_codes)) {
  cat("Codes present in real data but absent from synthetic data (expected for rare codes):\n")
  print(missing_codes)
}
cmp <- compare(synth, data_no_labels, stat = "counts", nrow = 3, ncol = 4, print.flag = FALSE)
pdf(file.path(output_dir, "compare_distributions_addit.pdf"), width = 12, height = 8)
for (p in if (inherits(cmp$plots, "ggplot")) list(cmp$plots) else cmp$plots) print(p)
dev.off()
cat("\nDistribution fit per variable (S_pMSE around 1 is good; much larger = check the plot):\n")
print(cmp$tab.utility)


## ---- Create fake IDs and then relabel variables ------------------------------------------------

syn_out <- back_to_numbers(synth$syn)

# Create new fake IDs with no link to any real participant ID.

syn_out <- cbind(fake_id = seq_len(nrow(syn_out)), syn_out)

# Now re-label

stopifnot(all(sapply(syn_out, is.numeric)))
cat("\nCoded variables, real data vs synthetic % (incl. missing). Check before release:\n")
real_data_num <- back_to_numbers(data_no_labels)
pct <- function(x, lv) round(100 * prop.table(table(addNA(factor(x, levels = lv), ifany = FALSE))), 1)
for (v in coded) {
  lv <- sort(unique(na.omit(real_data_num[[v]])))
  cat("\n", v, "\n")
  print(rbind(real_data = pct(real_data_num[[v]], lv), synthetic = pct(syn_out[[v]], lv)))
}

# Turn date variables back into dates

for (v in date_vars) syn_out[[v]] <- as.Date(syn_out[[v]], origin = "1970-01-01")

for (v in vars) {
  if (!is.null(value_labels[[v]]))
    syn_out[[v]] <- labelled(syn_out[[v]], labels = value_labels[[v]])
  attr(syn_out[[v]], "label") <- var_labels[[v]]
}


## ---- Create a FALSE_DATA flag as the first column ------------------------------

syn_out <- cbind(FALSE_DATA = "FALSE_DATA", syn_out)
attr(syn_out$FALSE_DATA, "label") <- "Synthetic data - not real participants"


## ---- Save as Stata, CSV and R data files-------------------------------------------------

# Text variables come out as numeric codes with value labels (e.g. 1 = "Male"),
# like Stata categorical variables. The CSV gets the codes only.

write_dta(syn_out, file.path(output_dir, paste0(output_file, ".dta")))
write.csv(zap_labels(syn_out), file.path(output_dir, paste0(output_file, ".csv")),
          row.names = FALSE)                                        # codes only; CSV can't hold labels
saveRDS(syn_out, file.path(output_dir, paste0(output_file, ".rds"))) # keeps labels; load with readRDS()

writeLines(c(
  "SYNTHETIC DATA - NOT REAL PARTICIPANTS",
  "",
  "This dataset was generated with the R package synthpop from real study data.",
  "It does not contain real participants and must not be used for research inference",
  "It is provided simply so analysis code can be run and checked.",
  "Results from it will differ from results in the real data.",
  "Guidance: Major-Smith et al. (2024) Wellcome Open Research 9:57.",
  "DOI 10.12688/wellcomeopenres.20530.2"),
  file.path(output_dir, "README_SYNTHETIC_DATA.txt"))

cat("\nSaved:", file.path(output_dir, output_file), "\n")
cat("Final Check Needed: run your analysis on this synthetic file and compare with the real data-run.\n")