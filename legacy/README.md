# Healthcare Management Analytics (legacy version)

> **Archived.** This is the first version of the project, built on a small synthetic dataset. The current project uses real New York State hospital data: see the [main README](../README.md).

## Project Overview

This project is a data analysis simulation designed to represent real-world hospital data management. Built using PostgreSQL, the project focuses on structuring a normalized relational database and executing complex queries to extract actionable business insights regarding patient demographics, doctor performance, treatment costs, and hospital revenue.

## Database Schema

The database consists of five core tables connected via foreign key constraints:

* **patients:** Stores demographic information, contact details, and insurance provider data.
* **doctors:** Contains physician profiles, including medical specialization, years of experience, and hospital branch assignments.
* **appointments:** Logs scheduling records, reasons for visits, and attendance statuses (Scheduled, Completed, Cancelled, No-show).
* **treatments:** Details specific medical procedures mapped to appointments, including descriptions and costs.
* **billing:** Tracks financial records, payment methods, and transaction statuses (Paid, Pending, Failed).

## Business Objectives

The SQL analysis is structured to answer 35 progressively complex business questions, focusing on the following core areas:

* **Financial Analysis:** Tracking cumulative hospital revenue, calculating average treatment costs, and identifying outstanding or failed payments.
* **Operational Efficiency:** Measuring department workload, analyzing hospital branch performance, and calculating appointment completion rates.
* **Performance Metrics:** Evaluating doctor patient loads, analyzing revenue contribution by physician, and assigning performance tiers.
* **Patient Behavior:** Tracking patient retention and calculating no-show and cancellation percentages.

## Project Structure

1. `sql_schema.sql`: Contains the schema definitions, table creation statements, and constraints required to build the database architecture.
2. `sql_queries.sql`: A structured list of 35 business questions categorized by difficulty level (Levels 1 through 6).
3. `sql_query_answers.sql`: The raw SQL executable scripts that provide the solutions to the proposed business questions.