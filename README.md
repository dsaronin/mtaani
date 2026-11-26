# MTAANI

`MTAANI` (`mtaani`) is a standalone, self-hosted Ruby/Sinatra/SQLite3 reverse-geocoding microservice that resolves single `(latitude, longitude)` coordinates into structured, human-readable place names (`local`, `region`, `nation`), ranked nearby geophysical/landmark features, and administrative divisions for LAN clients such as `GALLERY`.

---

## Quick Start

### Prerequisites
* Ruby `3.3.11` with RVM gemset `mtaani`
* System `sqlite3` package (`rake packages` to verify)

### Setup & Run
```bash
cp .env.example .env
bundle install
rake packages
bundle exec puma -C config/puma.rb
