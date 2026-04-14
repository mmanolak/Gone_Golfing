library(dplyr)
library(tidyr)
library(stringr)
library(readr)

# Determine robust paths based on current working directory
if (file.exists("Golf Courses-USA.csv")) {
  input_path <- "Golf Courses-USA.csv"
  output_dir <- "Phase 1 Parsing"
} else if (file.exists("../Golf Courses-USA.csv")) {
  input_path <- "../Golf Courses-USA.csv"
  output_dir <- "."
} else if (file.exists("2 - Work/Golf Courses-USA.csv")) {
  input_path <- "2 - Work/Golf Courses-USA.csv"
  output_dir <- "2 - Work/Phase 1 Parsing"
} else {
  stop("Cannot find Golf Courses-USA.csv. Please ensure your working directory is set correctly.")
}

# Create output folder if it doesn't exist
if (output_dir != ".") {
  dir.create(output_dir, showWarnings = FALSE)
}

# 1. Data Ingestion & Regex Parsing
raw_data <- read_csv(input_path, col_names = c("Longitude", "Latitude", "Name_State", "Details"), show_col_types = FALSE)
original_n <- nrow(raw_data)

parsed_data <- raw_data %>%
  mutate(
    Course_Name = str_remove(Name_State, "-.*$"),
    State_Abbr = str_extract(Name_State, "[A-Z]{2}$"),
    
    # Extract Ownership_Type from first set of parentheses
    Ownership_Type = str_extract(Details, "^\\([^)]+\\)"),
    Ownership_Type = str_remove_all(Ownership_Type, "[()]"),
    
    # Extract Holes from second set of parentheses
    Holes = as.numeric(str_extract(Details, "(?<=\\()\\d+(?= Holes\\))")),
    
    # Extract Zip_Code: 5 digits following the State_Abbr
    Zip_Code = str_extract(Details, paste0("(?<=", State_Abbr, " )\\d{5}")),
    
    # Extract City
    City = str_extract(Details, paste0(",([^,]+),", State_Abbr)),
    City = str_remove(City, "^,\\s*"),
    City = str_remove(City, paste0(",", State_Abbr)),
    
    # Extract Address
    Address = str_extract(Details, "\\), (.*?),(?=\\s*[^,]+,[A-Z]{2})"),
    Address = str_remove(Address, "^\\), "),
    Address = str_remove(Address, ",$")
  ) %>%
  select(Longitude, Latitude, Course_Name, State_Abbr, Ownership_Type, Holes, Address, City, Zip_Code)

# 2. Deduplication and ID Generation
cleaned_data <- parsed_data %>%
  mutate(
    Lat_Round = round(Latitude, 4),
    Lon_Round = round(Longitude, 4)
  ) %>%
  group_by(Lat_Round, Lon_Round, Course_Name) %>%
  arrange(desc(Holes)) %>%
  slice(1) %>%
  ungroup() %>%
  # Assign unique sequential integer
  mutate(course_id = row_number()) %>%
  select(course_id, Course_Name, Ownership_Type, Holes, Address, City, State_Abbr, Zip_Code, Longitude, Latitude)

final_n <- nrow(cleaned_data)
removed_n <- original_n - final_n

# Output Markdown table 1: Original N, Duplicates Removed, Final Cleaned N
cat("\n### Deduplication Summary\n")
cat("| Metric | Count |\n")
cat("|---|---|\n")
cat(sprintf("| Original N | %d |\n", original_n))
cat(sprintf("| Duplicates Removed | %d |\n", removed_n))
cat(sprintf("| Final Cleaned N | %d |\n", final_n))

# Output Markdown table 2: First 5 rows of fully parsed, cleaned dataset
head_data <- head(cleaned_data, 5) %>%
  select(course_id, Course_Name, Ownership_Type, Holes, City, State_Abbr, Longitude, Latitude)

cat("\n### Parsed Data Sample (First 5 Rows)\n")
cat("| course_id | Course_Name | Ownership_Type | Holes | City | State_Abbr | Longitude | Latitude |\n")
cat("|---|---|---|---|---|---|---|---|\n")
for(i in 1:nrow(head_data)) {
  row <- head_data[i, ]
  cat(sprintf("| %d | %s | %s | %s | %s | %s | %f | %f |\n", 
      row$course_id, 
      row$Course_Name, 
      ifelse(is.na(row$Ownership_Type), "NA", row$Ownership_Type), 
      ifelse(is.na(row$Holes), "NA", as.character(row$Holes)), 
      ifelse(is.na(row$City), "NA", row$City), 
      ifelse(is.na(row$State_Abbr), "NA", row$State_Abbr), 
      row$Longitude, 
      row$Latitude))
}

# 3. Output Generation: Save cleaned dataset
output_file <- file.path(output_dir, "Phase1_Parsed_Golf_Courses.csv")
write_csv(cleaned_data, output_file)
cat(sprintf("\nSuccess: Cleaned dataset saved to '%s'\n", output_file))
