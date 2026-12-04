# frozen_string_literal: true

module Mtaani
  class Environ
# *********************************************************
    module Weightings

      # 6-Tier Structural Domain Enum
      DOMAIN_TIERS = {
        0 => { key: :irrelevant, label: "irrelevant", description: "Unmapped or excluded feature classes" }.freeze,
        1 => { key: :trivial,    label: "trivial",    description: "Secondary crossings, vegetation cover, and marine bathymetry" }.freeze,
        2 => { key: :minor,      label: "minor",      description: "Point landmarks and topographic features (structures, peaks, islands)" }.freeze,
        3 => { key: :major,      label: "major",      description: "Primary natural and protected anchors (waterbodies, parks, reserves)" }.freeze,
        4 => { key: :settlement, label: "settlement", description: "Point-pinned human communities (cities, towns, villages, neighborhoods)" }.freeze,
        5 => { key: :district,   label: "district",   description: "Administrative and political jurisdictions (wards, counties, regions, nations)" }.freeze
      }.freeze

      DOMAIN_TIER_BY_KEY = DOMAIN_TIERS.each_with_object({}) do |(level, meta), acc|
        acc[meta[:key]] = level
      end.freeze

      DOMAIN_TIER_RANGE = (0..5).freeze

      # GeoNames feature_class -> Domain Tier Key & Integer
      FEATURE_CLASS_DOMAINS = {
        "A" => :district,
        "P" => :settlement,
        "H" => :major,
        "L" => :major,
        "S" => :minor,
        "T" => :minor,
        "R" => :trivial,
        "V" => :trivial,
        "U" => :trivial
      }.freeze

      FEATURE_CLASS_TIERS = FEATURE_CLASS_DOMAINS.transform_values do |domain_key|
        DOMAIN_TIER_BY_KEY.fetch(domain_key)
      end.freeze

      # Flat Sub-Type Weightings (0..100) keyed by "<feature_class>.<feature_code>"
      SUBTYPE_WEIGHTS = {
        # District (A)
        "A.PCLI"  => 100,
        "A.PCLS"  => 92,
        "A.PCLF"  => 90,
        "A.PCLD"  => 85,
        "A.PCLIX" => 82,
        "A.TERR"  => 80,
        "A.ADM1"  => 75,
        "A.ADM2"  => 60,
        "A.ADM3"  => 45,
        "A.ADM4"  => 35,
        "A.ADM5"  => 25,
        "A.ADMD"  => 20,
        "A.ZN"    => 15,
        "A.PCLH"  => 10,
        "A.ADMH"  => 8,
        "A.ADM1H" => 8,
        "A.ADM2H" => 8,
        "A.ADM3H" => 8,
        "A.ADM4H" => 8,

        # Settlement (P)
        "P.PPL"   => 90,
        "P.PPLC"  => 80,
        "P.PPLA"  => 70,
        "P.PPLG"  => 65,
        "P.PPLA2" => 60,
        "P.PPLA3" => 50,
        "P.PPLS"  => 50,
        "P.PPLA4" => 45,
        "P.PPLX"  => 45,
        "P.PPLA5" => 42,
        "P.PPLR"  => 30,
        "P.PPLL"  => 25,
        "P.PPLF"  => 20,

        # Major — Hydrographic (H)
        "H.FLLS"  => 95,
        "H.SPNG"  => 85,
        "H.PND"   => 70,
        "H.CRQL"  => 65,
        "H.COVE"  => 60,
        "H.RSV"   => 60,
        "H.HBR"   => 55,
        "H.LK"    => 55,
        "H.LGN"   => 45,
        "H.BAY"   => 35,
        "H.ESTY"  => 30,
        "H.MRSH"  => 25,
        "H.SWMP"  => 25,

        # Major — Protected Reserves & Areas (L)
        "L.RESN"  => 80,
        "L.RESF"  => 70,
        "L.RESW"  => 60,
        "L.PRT"   => 55,
        "L.PRK"   => 45,
        "L.AMUS"  => 40,
        "L.BTL"   => 35,
        "L.CMN"   => 30,
        "L.RESV"  => 28,
        "L.RESH"  => 18,

        # Minor — Structures (S)
        "S.AIRP"  => 95,
        "S.RSTN"  => 90,
        "S.BDG"   => 85,
        "S.DAM"   => 80,
        "S.CMP"   => 78,
        "S.CSTL"  => 75,
        "S.LTHSE" => 72,
        "S.OBPT"  => 60,
        "S.MNMT"  => 58,
        "S.RUIN"  => 55,
        "S.TOWR"  => 50,
        "S.MUS"   => 45,

        # Minor — Landforms (T)
        "T.PK"    => 95,
        "T.VLC"   => 95,
        "T.MT"    => 85,
        "T.PASS"  => 80,
        "T.CRTR"  => 75,
        "T.CLF"   => 70,
        "T.PT"    => 65,
        "T.CAPE"  => 65,
        "T.ISLS"  => 55,
        "T.ISL"   => 50,
        "T.HLL"   => 45,
        "T.BCH"   => 35,
        "T.DUNE"  => 25,

        # Trivial — Transit, Vegetation, Undersea (R, V, U)
        "R.FY"    => 60,
        "R.BDG"   => 55,
        "R.FORD"  => 50,
        "V.MDW"   => 45,
        "R.REST"  => 40,
        "V.GRV"   => 32,
        "V.FRST"  => 25,
        "R.JCT"   => 18
      }.freeze

      # Class-Level & Global Fallback Weights
      CLASS_DEFAULT_WEIGHTS = {
        "A" => 20,
        "P" => 30,
        "H" => 25,
        "L" => 25,
        "S" => 15,
        "T" => 25,
        "R" => 15,
        "V" => 10,
        "U" => 10
      }.freeze

      DEFAULT_SUBTYPE_WEIGHT = 5

      # District & Settlement Sub-Types for seeding WHITELIST
      SEED_WHITELIST_CODES = %w[
        A.ADM3
        P.PPL
        P.PPLA
        P.PPLA2
        P.PPLA3
        P.PPLA4
        P.PPLC
        P.PPLX
      ].freeze

      # Explicitly Excluded Sub-Types (rejected even when popularity_count >= POPULARITY_COUNT_CUTOFF)
      BLACKLIST = {
        # District — Top-Level Centroids & Generic Divisions (resolved via reference tables)
        "A.ADM1"  => true,
        "A.ADM2"  => true,
        "A.ADMD"  => true,

        # Settlement — Abandoned
        "P.PPLQ"  => true,

        # Major — Linear Waterways, Wells, Tanks & Broad/Industrial Areas
        "H.STM"   => true,
        "H.WLL"   => true,
        "H.CNL"   => true,
        "H.RSVT"  => true,
        "H.CHN"   => true,
        "H.STMB"  => true,
        "H.RPDS"  => true,
        "H.GLCR"  => true,
        "H.CRKT"  => true,
        "L.OILF"  => true,
        "L.AREA"  => true,
        "L.INDS"  => true,
        "L.RES"   => true,
        "L.RGNE"  => true,

        # Minor — Cemeteries, Abandoned Structures, Utility/Local Clutter & Linear/Broad Landforms
        "S.CMTY"  => true,
        "S.PO"    => true,
        "S.FRM"   => true,
        "S.RECG"  => true,
        "S.AIRH"  => true,
        "S.AIRQ"  => true,
        "S.SWT"   => true,
        "S.HSE"   => true,
        "S.REST"  => true,
        "S.CMPQ"  => true,
        "S.RSTNQ" => true,
        "S.STNM"  => true,
        "S.FRMQ"  => true,
        "S.LNDF"  => true,
        "S.BCN"   => true,
        "S.DAM"   => true,
        "S.SCH"   => true,
        "S.CH"    => true,
        "S.WHRF"  => true,
        "S.TOWR"  => true,
        "S.ATHF"  => true,
        "S.LTHSE" => true,
        "T.VAL"   => true,
        "T.RDGE"  => true,
        "T.PLN"   => true,
        "T.BAR"   => true,
        "T.DPR"   => true,
        "T.MTS"   => true,

        # Trivial — Junctions, Linear Routes, Cultivated Land & Undersea Features
        "R.RDJCT" => true,
        "R.TRL"   => true,
        "R.RD"    => true,
        "V.VIN"   => true,
        "V.CULT"  => true,
        "U.FLTU"  => true,
        "U.BSNU"  => true,
        "U.RFU"   => true,
        "U.SHLU"  => true
      }.freeze

      # Curated Table Whitelist Codes (✔)
      CURATED_WHITELIST_CODES = %w[
        P.PPL
        P.PPLX
        H.LK
        H.RSV
        H.SPNG
        H.BAY
        H.SWMP
        H.INLT
        H.OVF
        H.HBR
        L.PRK
        L.RESF
        S.CMP
        S.AIRP
        S.BDG
        S.MUS
        S.AIRF
        S.MAR
        S.STDM
        S.ARCH
        S.SQR
        S.HSTS
        S.RSTN
        T.MT
        T.ISL
        T.CAPE
        T.GAP
        T.CLF
        T.HLL
        T.BCH
        V.FRST
        R.TNL
      ].freeze

      # Unconditionally Admitted Sub-Types (Union of Seed, Curated Table, and Subtype Weight Keys minus Blacklist)
      WHITELIST = (
        SEED_WHITELIST_CODES +
        CURATED_WHITELIST_CODES +
        SUBTYPE_WEIGHTS.keys
      ).uniq
       .reject { |code| BLACKLIST[code] }
       .sort
       .each_with_object({}) { |code, acc| acc[code] = true }
       .freeze

      # Municipal Seat Terms for Special-Case S.BLDG Admission (US/TZ English, Kiswahili, Japanese, Turkish)
      CIVIC_BUILDING_TERMS = [
        "City Hall",
        "Town Hall",
        "Village Hall",
        "Municipal Building",
        "Ukumbi wa Jiji",
        "Ofisi ya Manispaa",
        "Manispaa",
        "Shiyakusho",
        "Kuyakusho",
        "Choyakuba",
        "Chōyakuba",
        "Murayakuba",
        "市役所",
        "区役所",
        "町役場",
        "村役場",
        "Belediyesi",
        "Belediye Binası",
        "Belediye Binasi"
      ].freeze

      CIVIC_BUILDING_PATTERN = Regexp.new(
        Regexp.union(CIVIC_BUILDING_TERMS).source,
        Regexp::IGNORECASE
      ).freeze


      # Lookup Helpers
      def self.domain_tier_for(feature_class)
        FEATURE_CLASS_TIERS.fetch(feature_class.to_s.upcase, DOMAIN_TIER_BY_KEY[:irrelevant])
      end

      def self.domain_key_for(feature_class)
        FEATURE_CLASS_DOMAINS.fetch(feature_class.to_s.upcase, :irrelevant)
      end

      def self.subtype_weight_for(feature_class, feature_code)
        fclass = feature_class.to_s.upcase
        fcode  = feature_code.to_s.upcase
        SUBTYPE_WEIGHTS.fetch("#{fclass}.#{fcode}") do
          CLASS_DEFAULT_WEIGHTS.fetch(fclass, DEFAULT_SUBTYPE_WEIGHT)
        end
      end

    end  # module

# *********************************************************
  end  # class
end  # module
