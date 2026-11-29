# Architecture

High-level architecture docs for web, mobile, backend, and data layers.

## Current diagrams (draw.io)

Open these in draw.io (desktop or app.diagrams.net). Each diagram is its own file with a single page.

| File | Diagram |
|---|---|
| `GawaGo_Context_Diagram.drawio` | Context Diagram: the platform as one system box, its five user roles, OpenRouteService (OSRM fallback), the email service and the PostgreSQL database, with one labelled line per data flow |
| `GawaGo_DFD_Level_1.drawio` | DFD Level 1: the ten main processes (1.0-10.0) as rounded boxes, with every user and outside service (Household, Worker, Visitor, Administrator, Superadmin, email, routing) drawn once; data stores sit beside the process that uses them and repeat where two processes share one |
| `GawaGo_DFD_Level_2.drawio` | DFD Level 2: all 38 sub-processes on one page, grouped in labelled boxes by parent process (1.0-10.0), coloured like the context diagram, with open-ended data stores (`D1 \| User Accounts`) and a data-store index. Thick blue arrows carry the data each sub-process hands to the next, so the page reads as one connected flow from sign-up to reports |
| `GawaGo_ERD_Chen.drawio` | ERD in Chen notation, laid out in rows: every entity with its attribute ovals stacked on both sides (keys underlined, derived dashed, multivalued double), all 36 relationships as diamonds between the rows, with cardinality |
| `GawaGo_Data_Schema_Diagram.drawio` (+ `.png`) | Data Schema Diagram: all 24 tables with every column, type and key (PK, FK, UQ, nullable), grouped and coloured by domain around `auth_user`. Each of the 37 foreign keys is a 90° line from its FK column to the primary key it references, with crow's-foot cardinality: required keys enter one side of the PK row and nullable keys the other, so `‖` and `o\|` never overlap. Lines to the same key merge into one trunk. Only two lines cross, each drawn with a hop. The PNG is a 2× export for documents |
| `GawaGo_Database_Schema.drawio` | dbdiagram-style schema: every table, column, type, PK/FK, with crow's-foot relationship lines |
| `GawaGo_Current_Database_Schema.dbml` | The same schema for dbdiagram.io (paste it in), plus the Django framework tables |

The Data Schema Diagram was generated from the Django models on 2026-11-05. The other files were generated from the Django models and the API on 2026-10-26, so they predate `accounts_bannedcredential` and the `primary_id_number` and `banned_match_username` columns on verification requests. In those diagrams no lines cross; in the DFD, entities and data stores repeat where needed, which is the standard DFD duplicate convention.

## Older figures

`Figure_3_3_*`, `Figure_3_4_*`, `GawaGo_Full_Data_Schema_ERD.drawio` and `Updated_Full_Data_Schema_ERD (1).drawio` predate the reports, chat, portfolio, audit-log and job-history tables, so they no longer match the database. They are kept for reference only.
