locals {
  # Common tags applied to every resource for cost attribution and cleanup verification
  common_tags = {
    Lesson  = var.lesson_slug
    Student = var.student
    Course  = "devops-mastery"
    Module  = "4-aws-managed-services"
  }

  # Derive a short name prefix used across resource identifiers
  # Prefix with "lesson-" so the name never starts with a digit (RDS subnet group requirement)
  name_prefix = "lesson-${var.lesson_slug}-${var.student}"
}
