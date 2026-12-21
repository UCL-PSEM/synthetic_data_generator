# Scripts for Creating a Synthetic Dataset from Pre-Existing Data.

## Scripts designed to run either on a Windows-based operating system or on the UCL Myriad HPC CLuster.

## These scripts are a work in progress but in theory do the following:

- Takes a list of raw variables in R, Stata, or csv format that an approved user has in an existing cohort dataset 

- Modifies data types such as categories, dates, text, etc to necessary format

- Synthesises replacements for all values whilst maintaining underlying data structure using the R package Synthpop

- Runs checks to ensure no identifiable data carried over

- Creates histograms and calculates S_pSMEs to check comparability between real and synthetic data

- Saves new synthetic dataset as R/Stata/CSV files

###############################################################################


- The script handles numeric, categorical, date and short text (category) variables.

- Free text and other text with many different values is refused, however, as otherwise synthpop would copy real participants' text into the synthetic data.

- Some parts may need modification depending on what variables are included for synthesis so adjust as appropriate


###############################################################################

## User Inputs

### Users simply need to set a few filepaths and conditions at the start of the script and everything should run automatically from this point


test_n <- XXXX     

_Change XXXX to number of participants to keep if you want only a subset of a larger dataset; otherwise replace XXXX with NULL to use everything_


input_file  <- "path/to/dir/filename.ext" 

_Change to input path and filename of real dataset to be used, filename must contain extension (e.g. .dta, .csv, etc)_

output_dir  <- "path/to/dir" 

_Change to output path where new synthetic dataset and other outputs should be stored_

output_file <- "filename" 

_Choose filename for new synthetic dataset (doesn't require filename extension)_



keep_as_is <- c()   

_Include variables here that are to be copied unchanged and not synthesised (e.g. study visit if longitudinal study)_

keep_negatives      <- c()  

_List any variables here in format ("var", "var") that have negative values so that these are not dropped as missing - e.g. c("deltas", "z scores")_

negative_to_missing <- TRUE 

_Change this to FALSE if you want to leave all negative values as they are rather than replacing them as missing_


### Further information on synthpop package can be found at https://synthpop.org.uk/index.html.

### Original paper describing synthpop package can be found at https://doi.org/10.18637/jss.v074.i11.

### Script contained here based in part on guidelines published by Major-Smith et al. 2024 Wellcome Open Res 9:57.

### 
