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
        "P.PPLQ"  => 10,
        "P.PPLW"  => 10,
        "P.PPLH"  => 10,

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
        "H.WTRH"  => 15,
        "H.PNDI"  => 10,

        # Major — Protected Reserves & Areas (L)
        "L.RESN"  => 80,
        "L.RESF"  => 70,
        "L.RESW"  => 60,
        "L.PRT"   => 55,
        "L.PRK"   => 45,
        "L.AMUS"  => 40,
        "L.BTL"   => 35,
        "L.RES"   => 35,
        "L.CMN"   => 30,
        "L.RESV"  => 28,
        "L.AREA"  => 22,
        "L.RESH"  => 18,
        "L.MILB"  => 15,
        "L.INDP"  => 10,
        "L.GRAZ"  => 8,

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
        "S.TMPL"  => 35,
        "S.MSQE"  => 30,
        "S.CH"    => 30,
        "S.HTL"   => 15,
        "S.BLDG"  => 10,
        "S.SCH"   => 10,
        "S.HSP"   => 10,
        "S.PO"    => 10,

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
        "T.PLN"   => 18,
        "T.MDFL"  => 10,

        # Trivial — Transit, Vegetation, Undersea (R, V, U)
        "R.FY"    => 60,
        "R.BDG"   => 55,
        "R.FORD"  => 50,
        "V.MDW"   => 45,
        "R.REST"  => 40,
        "U.RF"    => 35,
        "V.GRV"   => 32,
        "V.VIN"   => 30,
        "V.FRST"  => 25,
        "U.SHOL"  => 20,
        "R.JCT"   => 18,
        "V.HTH"   => 15,
        "V.GRSL"  => 12,
        "V.SCRB"  => 10,
        "V.CULT"  => 8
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

      # Pinned District & Settlement Sub-Types
      PINNED_WHITELIST_CODES = %w[
        A.ADM3
        P.PPL
        P.PPLA
        P.PPLA2
        P.PPLA3
        P.PPLA4
        P.PPLC
        P.PPLX
      ].freeze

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
