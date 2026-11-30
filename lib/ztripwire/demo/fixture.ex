defmodule Ztripwire.Demo.Fixture do
  alias Ztripwire.Accounts.Character
  alias Ztripwire.Demo.State
  alias Ztripwire.Layouts
  alias Ztripwire.Layouts.Layout

  alias Ztripwire.Mapping.{
    Comment,
    MapConnection,
    MapSystem,
    Signature,
    SystemActivity,
    SystemStat
  }

  alias Ztripwire.Mapping.Map, as: ChainMap
  alias Ztripwire.Masks.Mask
  alias Ztripwire.Masks.MaskCorporation
  alias Ztripwire.Settings.UserSettings

  @corporation_id 98_500_001
  @corporation_name "Demo Corporation"
  @alliance_id 99_000_001
  @alliance_name "Nine Lives Coalition"
  @demo_token "demo"
  @demo_scopes ["esi-ui.write_waypoint.v1", "esi-ui.open_window.v1"]

  @account_characters [
    %{
      id: 1,
      eve_id: 9_000_002,
      name: "Demo User",
      system_solar: 31_000_001,
      system_name: "J150321",
      ship_name: "Cenotaph",
      ship_type_id: 85_086,
      ship_type_name: "Cenotaph",
      tracked: true,
      initial: true,
      automapper: true,
      login_count: 37,
      systems_visited: 84,
      signatures_added: 128,
      signatures_updated: 34,
      signatures_deleted: 7,
      wormholes_added: 46,
      wormholes_updated: 12,
      wormholes_deleted: 3,
      comments_added: 19,
      comments_updated: 4,
      comments_deleted: 1
    },
    %{
      id: 2,
      eve_id: 9_000_003,
      name: "Nova Kess",
      system_solar: 30_000_142,
      system_name: "Jita",
      ship_name: "Undertow",
      ship_type_id: 29_984,
      ship_type_name: "Tengu",
      tracked: false,
      initial: true,
      automapper: false,
      login_count: 18,
      systems_visited: 52,
      signatures_added: 41,
      signatures_updated: 11,
      signatures_deleted: 2,
      wormholes_added: 17,
      wormholes_updated: 6,
      wormholes_deleted: 1,
      comments_added: 7,
      comments_updated: 2,
      comments_deleted: 0
    },
    %{
      id: 3,
      eve_id: 9_000_004,
      name: "Iris Vale",
      system_solar: 30_002_187,
      system_name: "Amarr",
      ship_name: "Quiet Field",
      ship_type_id: 33_468,
      ship_type_name: "Astero",
      tracked: false,
      initial: true,
      automapper: false,
      login_count: 9,
      systems_visited: 31,
      signatures_added: 22,
      signatures_updated: 5,
      signatures_deleted: 1,
      wormholes_added: 8,
      wormholes_updated: 3,
      wormholes_deleted: 0,
      comments_added: 4,
      comments_updated: 1,
      comments_deleted: 0
    },
    %{
      id: 4,
      eve_id: 9_000_005,
      name: "Rook Mercer",
      system_solar: 30_000_142,
      system_name: "Jita",
      ship_name: "Long Odds",
      ship_type_id: 22_456,
      ship_type_name: "Sabre",
      tracked: false,
      initial: false,
      automapper: false,
      login_count: 2,
      systems_visited: 12,
      signatures_added: 6,
      signatures_updated: 2,
      signatures_deleted: 0,
      wormholes_added: 2,
      wormholes_updated: 1,
      wormholes_deleted: 0,
      comments_added: 1,
      comments_updated: 0,
      comments_deleted: 0
    },
    %{
      id: 5,
      eve_id: 9_000_006,
      name: "Sena Rho",
      system_solar: 30_002_187,
      system_name: "Amarr",
      ship_name: "Good Company",
      ship_type_id: 33_470,
      ship_type_name: "Stratios",
      tracked: false,
      initial: false,
      automapper: false,
      login_count: 1,
      systems_visited: 7,
      signatures_added: 3,
      signatures_updated: 1,
      signatures_deleted: 0,
      wormholes_added: 1,
      wormholes_updated: 0,
      wormholes_deleted: 0,
      comments_added: 0,
      comments_updated: 0,
      comments_deleted: 0
    }
  ]

  @masks [
    %{id: 2, name: "Private", kind: "personal"},
    %{id: 3, name: "Public", kind: "public"},
    %{
      id: 4,
      name: @corporation_name,
      kind: "corporation",
      eve_owner_id: @corporation_id,
      owner_type: "corporation"
    }
  ]

  @favorite_systems [31_000_001, 30_002_053, 30_000_144, 30_001_363]

  @chain_systems [
    %{
      solar_system_id: 31_000_001,
      name: "J150321",
      alias: "Home",
      sys_class: "C2",
      favorite: true,
      x: 120.0,
      y: 120.0
    },
    %{solar_system_id: 31_000_002, name: "J150322", sys_class: "C3", x: 360.0, y: 260.0},
    %{solar_system_id: 31_000_003, name: "J150323", sys_class: "C5", x: 600.0, y: 140.0},
    %{
      solar_system_id: 31_000_004,
      name: "J150324",
      sys_class: "C4",
      x: 780.0,
      y: 330.0,
      effect: "Magnetar",
      statics: ["C247", "H900"]
    },
    %{solar_system_id: 31_000_099, name: "J150325", sys_class: "C6", x: 480.0, y: 470.0},
    %{solar_system_id: 31_000_006, name: "J150326", sys_class: "C1", x: 880.0, y: 200.0},
    %{solar_system_id: 30_000_142, name: "Jita", security: 0.9, x: 880.0, y: 380.0},
    %{solar_system_id: 30_002_813, name: "Tama", security: 0.2, x: 700.0, y: 540.0},
    %{solar_system_id: 30_004_759, name: "1DQ1-A", security: -1.0, x: 450.0, y: 560.0},
    %{
      solar_system_id: 31_000_010,
      name: "Raravoss",
      alias: "Pochven",
      sys_class: "Trig",
      x: 200.0,
      y: 540.0
    },
    %{solar_system_id: 31_000_011, name: "J150327", sys_class: "C4", x: 240.0, y: 300.0},
    %{solar_system_id: 31_000_012, name: "J150328", sys_class: "C2", x: 120.0, y: 460.0},
    %{solar_system_id: 30_002_659, name: "Dodixie", security: 0.9, x: 240.0, y: 620.0},
    %{solar_system_id: 31_000_013, name: "J150329", sys_class: "C5", x: 300.0, y: 30.0},
    %{solar_system_id: 31_000_014, name: "J150330", sys_class: "C2", x: 500.0, y: 20.0},
    %{solar_system_id: 30_002_187, name: "Amarr", security: 1.0, x: 700.0, y: 40.0},
    %{solar_system_id: 31_000_015, name: "J150331", sys_class: "C5", x: 980.0, y: 480.0},
    %{
      solar_system_id: 31_000_016,
      name: "J150332",
      sys_class: "C4",
      effect: "Red Giant",
      x: 620.0,
      y: 660.0
    },
    %{solar_system_id: 31_000_017, name: "J150333", sys_class: "C4", x: 60.0, y: 620.0},
    %{solar_system_id: 31_000_018, name: "J150334", sys_class: "C1", x: 620.0, y: 300.0},
    %{solar_system_id: 30_002_510, name: "Rens", security: 0.9, x: 460.0, y: 120.0},
    %{solar_system_id: 31_000_019, name: "J150335", sys_class: "C6", x: 830.0, y: 90.0},
    %{solar_system_id: 31_000_020, name: "J150336", sys_class: "C5", x: 950.0, y: 280.0},
    %{solar_system_id: 31_000_021, name: "J150337", sys_class: "C3", x: 780.0, y: 420.0},
    %{solar_system_id: 31_000_022, name: "J150338", sys_class: "C4", x: 1_020.0, y: 200.0},
    %{unknown: true, solar_system_id: 0, name: "unknown", x: 780.0, y: 540.0},
    %{unknown: true, solar_system_id: 0, name: "unknown", x: 1_120.0, y: 340.0}
  ]

  @chain_links [
    {0, 1, "O477", "stable", "stable"},
    {1, 2, "N770", "destab", "stable"},
    {2, 3, "E175", "stable", "critical"},
    {2, 4, "V753", "critical", "stable"},
    {4, 5, "Q317", "stable", "stable"},
    {5, 6, "N110", "stable", "stable"},
    {3, 7, "N290", "stable", "stable"},
    {3, 8, "K329", "stable", "stable"},
    {4, 9, "F216", "stable", "stable"},
    {0, 10, "Y683", "stable", "stable"},
    {10, 11, "N766", "stable", "stable"},
    {11, 12, "B274", "stable", "stable"},
    {0, 13, "N062", "stable", "stable"},
    {13, 14, "D364", "stable", "stable"},
    {14, 15, "B274", "stable", "stable"},
    {6, 16, "M555", "stable", "stable"},
    {8, 17, "O128", "destab", "stable"},
    {9, 18, "R081", "stable", "stable"},
    {2, 19, "Y790", "stable", "stable"},
    {15, 20, "A641", "stable", "stable"},
    {15, 21, "B041", "stable", "stable"},
    {3, 22, "H900", "stable", "stable"},
    {19, 23, "K162", "stable", "stable"},
    {21, 24, "K162", "stable", "stable"},
    {23, 25, "N062", "stable", "stable"},
    {24, 26, "B274", "stable", "stable"},
    {4, 15, "B520", "stable", "stable"}
  ]

  @chain_signatures %{
    0 => [
      %{
        sig_id: "ABC-123",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (O477)"
      },
      %{
        sig_id: "ABC-124",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y683)"
      },
      %{
        sig_id: "ABC-125",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N062)"
      },
      %{
        sig_id: "DEF-456",
        kind: "signature",
        site_type: "combat",
        type_name: "Serpentis Frigate Den",
        life_length: 1_800
      },
      %{sig_id: "GHI-789", kind: "signature", site_type: "data", type_name: "Ruined Data Site"}
    ],
    1 => [
      %{
        sig_id: "JKL-012",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (O477)"
      },
      %{
        sig_id: "BCD-124",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N770)"
      },
      %{sig_id: "MNO-345", kind: "signature", site_type: "relic", type_name: "Ruined Relic Site"},
      %{sig_id: "PQR-678", kind: "anomaly", site_type: "combat", type_name: "Forsaken Hub"}
    ],
    2 => [
      %{
        sig_id: "STU-902",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N770)"
      },
      %{
        sig_id: "VWX-234",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (E175)"
      },
      %{
        sig_id: "TUV-681",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (V753)"
      },
      %{
        sig_id: "TUV-682",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y790)"
      },
      %{
        sig_id: "STU-901",
        kind: "signature",
        site_type: "gas",
        type_name: "Sizeable Perimeter Withdrawal"
      },
      %{
        sig_id: "YZA-567",
        kind: "signature",
        site_type: "ore",
        type_name: "Rarified Core Deposit"
      }
    ],
    3 => [
      %{
        sig_id: "EFG-123",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (E175)"
      },
      %{
        sig_id: "FGH-892",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N290)"
      },
      %{
        sig_id: "FGH-893",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K329)"
      },
      %{
        sig_id: "FGH-894",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (H900)"
      },
      %{sig_id: "BCD-890", kind: "anomaly", site_type: "combat", type_name: "Sanctum"}
    ],
    4 => [
      %{
        sig_id: "HIJ-457",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (V753)"
      },
      %{
        sig_id: "HIJ-458",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Q317)"
      },
      %{
        sig_id: "IJK-124",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (F216)"
      },
      %{
        sig_id: "LPQ-701",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B520)"
      },
      %{sig_id: "HIJ-456", kind: "signature", site_type: "data", type_name: "Central Data Site"},
      %{
        sig_id: "KLM-789",
        kind: "signature",
        site_type: "combat",
        type_name: "Blood Raider Naval Shipyard"
      }
    ],
    5 => [
      %{
        sig_id: "NOP-012",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Q317)"
      },
      %{
        sig_id: "IJK-125",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N110)"
      },
      %{sig_id: "QRS-345", kind: "signature", site_type: "relic", type_name: "Ruined Relic Site"}
    ],
    6 => [
      %{
        sig_id: "KLM-791",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N110)"
      },
      %{
        sig_id: "TUV-679",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (M555)"
      },
      %{sig_id: "TUV-678", kind: "anomaly", site_type: "combat", type_name: "Forsaken Hub"},
      %{sig_id: "WXY-901", kind: "signature", site_type: "data", type_name: "Central Data Site"},
      %{
        sig_id: "GHI-789",
        kind: "signature",
        site_type: "data",
        type_name: "Ruined Data Site",
        life_length: 10_800
      },
      %{sig_id: "AAA-111", kind: "signature", site_type: "unknown"},
      %{sig_id: "BBB-222", kind: "signature", site_type: "unknown"}
    ],
    7 => [
      %{
        sig_id: "ZAB-235",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N290)"
      },
      %{
        sig_id: "ZAB-234",
        kind: "signature",
        site_type: "combat",
        type_name: "Serpentis Rally Point"
      },
      %{
        sig_id: "CDE-567",
        kind: "signature",
        site_type: "gas",
        type_name: "Vast Frontier Reservoir"
      },
      %{
        sig_id: "ZZZ-001",
        kind: "signature",
        site_type: "relic",
        type_name: "Ruined Relic Site",
        expires_in: -3_600
      },
      %{sig_id: "CCC-333", kind: "signature", site_type: "unknown"}
    ],
    8 => [
      %{
        sig_id: "IJK-123",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K329)"
      },
      %{
        sig_id: "FGH-891",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (O128)"
      },
      %{sig_id: "FGH-890", kind: "anomaly", site_type: "combat", type_name: "Sanctum"}
    ],
    9 => [
      %{
        sig_id: "LMN-456",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (F216)"
      },
      %{
        sig_id: "LMN-458",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (R081)"
      }
    ],
    10 => [
      %{
        sig_id: "OPQ-789",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y683)"
      },
      %{
        sig_id: "OPQ-790",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N766)"
      },
      %{sig_id: "RST-012", kind: "signature", site_type: "combat", type_name: "Guristas Hub"}
    ],
    11 => [
      %{
        sig_id: "UVW-345",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N766)"
      },
      %{
        sig_id: "UVW-347",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      }
    ],
    12 => [
      %{
        sig_id: "XYZ-679",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      },
      %{sig_id: "XYZ-678", kind: "anomaly", site_type: "combat", type_name: "Forsaken Hub"}
    ],
    13 => [
      %{
        sig_id: "KLM-790",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N062)"
      },
      %{
        sig_id: "KLM-792",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (D364)"
      }
    ],
    14 => [
      %{
        sig_id: "NOP-013",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (D364)"
      },
      %{
        sig_id: "NOP-014",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      }
    ],
    15 => [
      %{
        sig_id: "QRS-346",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      },
      %{
        sig_id: "QRS-347",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (A641)"
      },
      %{
        sig_id: "RST-015",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B041)"
      },
      %{
        sig_id: "LPQ-702",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B520)"
      }
    ],
    16 => [
      %{
        sig_id: "RST-013",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (M555)"
      }
    ],
    17 => [
      %{
        sig_id: "TUV-680",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (O128)"
      }
    ],
    18 => [
      %{
        sig_id: "UVW-346",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (R081)"
      }
    ],
    19 => [
      %{
        sig_id: "VWX-235",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y790)"
      }
    ],
    20 => [
      %{
        sig_id: "WXY-902",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (A641)"
      }
    ],
    21 => [
      %{
        sig_id: "XYZ-680",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B041)"
      }
    ],
    22 => [
      %{
        sig_id: "YZA-568",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (H900)"
      }
    ],
    23 => [
      %{
        sig_id: "KLM-793",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K162)"
      },
      %{
        sig_id: "KLM-795",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N062)"
      }
    ],
    24 => [
      %{
        sig_id: "KLM-794",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K162)"
      },
      %{
        sig_id: "KLM-796",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      }
    ]
  }

  @public_systems [
    %{
      solar_system_id: 31_000_005,
      name: "Thera",
      alias: "Home",
      sys_class: "Thera",
      x: 120.0,
      y: 120.0
    },
    %{solar_system_id: 30_000_142, name: "Jita", security: 0.9, x: 360.0, y: 260.0},
    %{solar_system_id: 30_002_187, name: "Amarr", security: 1.0, x: 620.0, y: 140.0},
    %{solar_system_id: 31_000_003, name: "J150323", sys_class: "C5", x: 620.0, y: 340.0},
    %{
      solar_system_id: 31_000_018,
      name: "J150334",
      sys_class: "C1",
      effect: "Pulsar",
      x: 380.0,
      y: 470.0
    },
    %{
      solar_system_id: 31_000_040,
      name: "J150400",
      sys_class: "C4",
      statics: ["C247"],
      x: 860.0,
      y: 260.0
    },
    %{unknown: true, solar_system_id: 0, name: "unknown", x: 860.0, y: 470.0}
  ]

  @public_links [
    {0, 1, "R943", "stable", "stable"},
    {0, 3, "U210", "stable", "stable"},
    {1, 2, "B274", "stable", "stable"},
    {3, 4, "N770", "stable", "stable"},
    {3, 5, "Y790", "stable", "stable"},
    {5, 6, "K162", "stable", "stable"}
  ]

  @public_signatures %{
    0 => [
      %{
        sig_id: "THR-101",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (R943)"
      },
      %{
        sig_id: "THR-102",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (U210)"
      },
      %{sig_id: "THR-103", kind: "signature", site_type: "relic", type_name: "Ruined Relic Site"}
    ],
    1 => [
      %{
        sig_id: "JIT-201",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (R943)"
      },
      %{
        sig_id: "JIT-202",
        kind: "signature",
        site_type: "data",
        type_name: "Central Data Site",
        life_length: 7_200
      }
    ],
    2 => [
      %{
        sig_id: "AMA-301",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      }
    ],
    3 => [
      %{
        sig_id: "C5A-401",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (U210)"
      },
      %{
        sig_id: "C5A-402",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N770)"
      },
      %{
        sig_id: "C5A-403",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y790)"
      },
      %{sig_id: "C5A-404", kind: "anomaly", site_type: "combat", type_name: "Sanctum"}
    ],
    4 => [
      %{
        sig_id: "C1B-501",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N770)"
      }
    ],
    5 => [
      %{
        sig_id: "C4C-601",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (Y790)"
      },
      %{
        sig_id: "C4C-602",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K162)"
      },
      %{
        sig_id: "C4C-603",
        kind: "signature",
        site_type: "gas",
        type_name: "Vast Frontier Reservoir"
      }
    ]
  }

  @private_systems [
    %{
      solar_system_id: 31_000_050,
      name: "J150500",
      alias: "Home",
      sys_class: "C4",
      effect: "Wolf Rayet",
      statics: ["C247"],
      x: 120.0,
      y: 120.0
    },
    %{solar_system_id: 30_000_142, name: "Jita", security: 0.9, x: 380.0, y: 260.0},
    %{solar_system_id: 30_002_510, name: "Rens", security: 0.9, x: 620.0, y: 140.0},
    %{solar_system_id: 30_002_659, name: "Dodixie", security: 0.9, x: 620.0, y: 340.0},
    %{solar_system_id: 31_000_051, name: "J150501", sys_class: "C3", x: 380.0, y: 470.0},
    %{unknown: true, solar_system_id: 0, name: "unknown", x: 860.0, y: 260.0}
  ]

  @private_links [
    {0, 1, "B520", "stable", "stable"},
    {0, 2, "B274", "stable", "stable"},
    {0, 3, "N110", "stable", "stable"},
    {0, 4, "C247", "stable", "stable"},
    {4, 5, "K162", "stable", "stable"}
  ]

  @private_signatures %{
    0 => [
      %{
        sig_id: "CRP-101",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B520)"
      },
      %{
        sig_id: "CRP-102",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      },
      %{
        sig_id: "CRP-103",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N110)"
      },
      %{
        sig_id: "CRP-104",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (C247)"
      },
      %{sig_id: "CRP-105", kind: "anomaly", site_type: "combat", type_name: "Forsaken Hub"}
    ],
    1 => [
      %{
        sig_id: "CRJ-201",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B520)"
      },
      %{sig_id: "CRJ-202", kind: "signature", site_type: "relic", type_name: "Ruined Relic Site"}
    ],
    2 => [
      %{
        sig_id: "CRR-301",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (B274)"
      }
    ],
    3 => [
      %{
        sig_id: "CRD-401",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (N110)"
      }
    ],
    4 => [
      %{
        sig_id: "CRC-501",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (C247)"
      },
      %{
        sig_id: "CRC-502",
        kind: "signature",
        site_type: "wormhole",
        type_name: "Unstable Wormhole (K162)"
      }
    ]
  }

  @paste Enum.join(
           [
             "TUV-679\tCosmic Signature\tUnstable Wormhole (M555)\t100.00%\t1.21 AU",
             "KLM-791\tCosmic Signature\tUnstable Wormhole (N110)\t100.00%\t0.42 AU",
             "TUV-678\tCosmic Anomaly\tForsaken Hub\t100.00%\t1.05 AU",
             "WXY-901\tCosmic Signature\tCentral Data Site\t87.50%\t2.40 AU",
             "AAA-111\tCosmic Signature\t100.00%\t3.10 AU",
             "QWE-111\tCosmic Signature\t12.50%\t4.20 AU",
             "RTY-222"
           ],
           "\n"
         )

  def paste, do: @paste

  def corporation_id, do: @corporation_id

  def corporation_name, do: @corporation_name

  def alliance_id, do: @alliance_id

  def alliance_name, do: @alliance_name

  def build do
    now = now()
    {characters, character_pool} = build_account_characters(now)

    state = %State{
      character: hd(characters),
      characters: characters,
      character_pool: character_pool,
      locations: seed_locations(),
      masks: [],
      members: %{},
      mask_corporations: %{},
      branding: %{
        corporation_id: @corporation_id,
        name: @corporation_name,
        image_url: "/images/alliance-default.png"
      },
      settings: %UserSettings{favorite_systems: @favorite_systems},
      layouts: [],
      next_id: 10
    }

    {masks, state} = build_masks(state, now)
    state = seed_memberships(state, masks, now)
    state = seed_mask_corporations(state, masks, now)

    [private, public, corporation] = masks
    {state, corporation_map} = build_chain(state, corporation, now, 5)
    state = add_extra_view(state, corporation_map, now)
    {state, _map} = build_chain(state, public, now, 7)
    {state, _map} = build_chain(state, private, now, 8)

    state
    |> seed_stats(now)
    |> seed_activities(now)
    |> seed_layout(now)
  end

  def build_chain(%State{} = state, %Mask{} = mask, now \\ nil, map_id \\ nil) do
    now = now || now()
    {map_id, state} = if map_id, do: {map_id, state}, else: State.take_id(state)
    template = template(mask)

    map = %ChainMap{
      id: map_id,
      name: template.map.name,
      mask_id: mask.id,
      home_solar_system_id: template.map.home_solar_system_id,
      home_name: template.map.home_name,
      inserted_at: now,
      updated_at: now
    }

    {systems, state} = build_systems(state, mask, template.systems, now)
    {connections, state} = build_connections(state, mask, template.links, systems, now)
    {signatures, state} = build_signatures(state, systems, template.signatures, now)
    {comments, state} = build_comments(state, systems, mask, template.notes, now)

    state = %{
      state
      | maps: state.maps ++ [map],
        systems: state.systems ++ systems,
        connections: state.connections ++ connections,
        signatures: state.signatures ++ signatures,
        comments: state.comments ++ comments
    }

    {state, map}
  end

  defp build_account_characters(now) do
    characters = Enum.map(@account_characters, &build_character(&1, now))

    {Enum.filter(characters, &initial_character?/1),
     Enum.reject(characters, &initial_character?/1)}
  end

  defp initial_character?(character) do
    Enum.any?(@account_characters, &(&1.eve_id == character.eve_id and &1.initial))
  end

  defp build_character(spec, now) do
    %Character{
      id: spec.id,
      eve_id: spec.eve_id,
      name: spec.name,
      corporation_id: @corporation_id,
      corporation_name: @corporation_name,
      alliance_id: @alliance_id,
      alliance_name: @alliance_name,
      is_admin: true,
      ship_on_chain: true,
      character_on_chain: true,
      automapper: spec.automapper,
      tracked: spec.tracked,
      refresh_token: @demo_token,
      scopes: @demo_scopes,
      last_login_at: now,
      login_count: spec.login_count,
      systems_visited: spec.systems_visited,
      signatures_added: spec.signatures_added,
      signatures_updated: spec.signatures_updated,
      signatures_deleted: spec.signatures_deleted,
      wormholes_added: spec.wormholes_added,
      wormholes_updated: spec.wormholes_updated,
      wormholes_deleted: spec.wormholes_deleted,
      comments_added: spec.comments_added,
      comments_updated: spec.comments_updated,
      comments_deleted: spec.comments_deleted,
      inserted_at: now,
      updated_at: now
    }
  end

  defp seed_locations do
    Map.new(@account_characters, fn spec ->
      {spec.eve_id,
       %{
         solar_system_id: spec.system_solar,
         system_name: spec.system_name,
         ship_name: spec.ship_name,
         ship_type_id: spec.ship_type_id,
         ship_type_name: spec.ship_type_name,
         online: true
       }}
    end)
  end

  defp build_masks(state, now) do
    Enum.map_reduce(@masks, state, fn attrs, state ->
      mask = %Mask{
        id: attrs.id,
        name: attrs.name,
        kind: attrs.kind,
        eve_owner_id: attrs[:eve_owner_id],
        owner_type: attrs[:owner_type],
        inserted_at: now,
        updated_at: now
      }

      {mask, %{state | masks: state.masks ++ [mask]}}
    end)
  end

  defp seed_memberships(state, masks, now) do
    private = Enum.find(masks, &(&1.kind == "personal"))
    public = Enum.find(masks, &(&1.kind == "public"))
    corporation = Enum.find(masks, &(&1.kind == "corporation"))
    mates = Enum.map(Ztripwire.Demo.mates(), &mate_character(&1, now))

    members = %{
      private.id => state.characters,
      public.id => state.characters,
      corporation.id => state.characters ++ mates ++ [guest_character(now)]
    }

    %{state | members: members}
  end

  defp guest_character(now) do
    %Character{
      id: 9_600_001,
      eve_id: 9_600_001,
      name: "Guest Pilot",
      corporation_id: 98_500_099,
      corporation_name: "Guest Holdings",
      is_admin: false,
      ship_on_chain: true,
      character_on_chain: true,
      automapper: false,
      tracked: false,
      inserted_at: now,
      updated_at: now
    }
  end

  defp seed_mask_corporations(state, masks, now) do
    corporation = Enum.find(masks, &(&1.kind == "corporation"))

    row = %MaskCorporation{
      id: 1,
      mask_id: corporation.id,
      corporation_id: @corporation_id,
      name: @corporation_name,
      inserted_at: now,
      updated_at: now
    }

    %{state | mask_corporations: %{corporation.id => [row]}}
  end

  defp mate_character(mate, now) do
    %Character{
      id: mate.eve_id,
      eve_id: mate.eve_id,
      name: mate.name,
      corporation_id: @corporation_id,
      corporation_name: @corporation_name,
      alliance_id: @alliance_id,
      alliance_name: @alliance_name,
      is_admin: false,
      ship_on_chain: true,
      character_on_chain: true,
      automapper: false,
      tracked: false,
      inserted_at: now,
      updated_at: now
    }
  end

  defp template(%Mask{kind: "personal"}) do
    %{
      map: %{name: "Private", home_solar_system_id: 31_000_050, home_name: "J150500"},
      systems: @private_systems,
      links: @private_links,
      signatures: @private_signatures,
      notes: []
    }
  end

  defp template(%Mask{kind: "public"}) do
    %{
      map: %{name: "Thera Run", home_solar_system_id: 31_000_005, home_name: "Thera"},
      systems: @public_systems,
      links: @public_links,
      signatures: @public_signatures,
      notes: []
    }
  end

  defp template(%Mask{kind: "corporation"}) do
    %{
      map: %{name: "Demo", home_solar_system_id: 31_000_001, home_name: "J150321"},
      systems: @chain_systems,
      links: @chain_links,
      signatures: @chain_signatures,
      notes: []
    }
  end

  defp template(%Mask{}) do
    %{
      map: %{name: "Home", home_solar_system_id: 30_000_142, home_name: "Jita"},
      systems: [%{solar_system_id: 30_000_142, name: "Jita", security: 0.9, x: 880.0, y: 380.0}],
      links: [],
      signatures: %{},
      notes: []
    }
  end

  defp build_systems(state, mask, specs, now) do
    Enum.map_reduce(specs, state, fn attrs, state ->
      {id, state} = State.take_id(state)

      system = %MapSystem{
        id: id,
        mask_id: mask.id,
        solar_system_id: attrs[:solar_system_id],
        name: attrs[:name],
        alias: attrs[:alias],
        security: attrs[:security],
        sys_class: attrs[:sys_class],
        effect: attrs[:effect],
        statics: attrs[:statics] || [],
        favorite: attrs[:favorite] || false,
        unknown: attrs[:unknown] || false,
        x: attrs[:x] || 0.0,
        y: attrs[:y] || 0.0,
        inserted_at: now,
        updated_at: now
      }

      {system, state}
    end)
  end

  defp build_connections(state, mask, links, systems, now) do
    Enum.map_reduce(links, state, fn {from_idx, to_idx, hole_type, mass, time}, state ->
      {id, state} = State.take_id(state)
      from = Enum.at(systems, from_idx)
      to = Enum.at(systems, to_idx)

      connection = %MapConnection{
        id: id,
        mask_id: mask.id,
        from_system_id: from.id,
        to_system_id: to.id,
        from_system: from,
        to_system: to,
        hole_type: hole_type,
        mass_status: mass,
        time_status: time,
        inserted_at: now,
        updated_at: now
      }

      {connection, state}
    end)
  end

  defp build_signatures(state, systems, specs, now) do
    character = state.character

    systems
    |> Enum.with_index()
    |> Enum.flat_map_reduce(state, fn {system, idx}, state ->
      specs
      |> Elixir.Map.get(idx, [])
      |> Enum.map_reduce(state, fn attrs, state ->
        {id, state} = State.take_id(state)
        life = attrs[:life_length] || 259_200
        inserted = DateTime.add(now, -idx * 37 - 5, :minute)

        expires_at =
          case attrs[:expires_in] do
            nil -> DateTime.add(now, life, :second)
            seconds -> DateTime.add(now, seconds, :second)
          end

        signature = %Signature{
          id: id,
          map_system_id: system.id,
          sig_id: attrs.sig_id,
          kind: attrs[:kind] || "signature",
          type_name: attrs[:type_name],
          type_id: attrs[:type_id],
          site_type: attrs[:site_type] || "unknown",
          bookmark: attrs[:bookmark],
          life_length: life,
          expires_at: expires_at,
          created_by_id: character.id,
          updated_by_id: character.id,
          created_by: character,
          updated_by: character,
          inserted_at: inserted,
          updated_at: inserted
        }

        {signature, state}
      end)
    end)
  end

  defp build_comments(state, systems, mask, extra, now) do
    jita = Enum.find(systems, &(&1.name == "Jita")) || List.first(systems)
    bodies = Ztripwire.Mapping.welcome_notes() ++ extra

    Enum.map_reduce(bodies, state, fn body, state ->
      {id, state} = State.take_id(state)

      comment = %Comment{
        id: id,
        map_system_id: jita.id,
        character_id: state.character.id,
        character: state.character,
        mask_id: mask.id,
        mask: mask,
        body: body,
        inserted_at: now,
        updated_at: now
      }

      {comment, state}
    end)
  end

  defp add_extra_view(state, %ChainMap{} = primary, now) do
    systems =
      state.systems
      |> Enum.filter(&(&1.mask_id == primary.mask_id))
      |> Enum.sort_by(& &1.id)

    jita = Enum.find(systems, &(&1.name == "Jita"))

    if jita do
      map = %ChainMap{
        id: 6,
        name: "Trade Hub",
        mask_id: primary.mask_id,
        home_solar_system_id: jita.solar_system_id,
        home_name: jita.name,
        inserted_at: now,
        updated_at: now
      }

      %{state | maps: state.maps ++ [map]}
    else
      state
    end
  end

  defp seed_stats(state, now) do
    corporation = Enum.find(state.masks, &(&1.kind == "corporation"))
    systems = Enum.filter(state.systems, &(&1.mask_id == corporation.id))

    stats =
      [
        {Enum.find(systems, &(&1.name == "Jita")), 18, 4, 12},
        {Enum.find(systems, &(&1.alias == "Home")), 7, 0, 9},
        {Enum.find(systems, &(&1.name == "J150324")), 3, 2, 5},
        {Enum.find(systems, &(&1.name == "J150325")), 0, 3, 2}
      ]
      |> Enum.reject(fn {system, _jumps, _kills, _visits} -> is_nil(system) end)
      |> Enum.map(fn {system, jumps, kills, visits} ->
        %SystemStat{
          map_system_id: system.id,
          jumps: jumps,
          kills: kills,
          visits: visits,
          recorded_at: now
        }
      end)

    %{state | stats: stats}
  end

  defp seed_activities(state, now) do
    activities =
      for solar_system_id <- [30_000_142, 30_002_187, 30_004_759],
          index <- 0..55 do
        recorded_at = DateTime.add(now, -index * 3 * 3600, :second)
        seed = :erlang.phash2({solar_system_id, index}, 100)

        %SystemActivity{
          solar_system_id: solar_system_id,
          recorded_at: recorded_at,
          ship_jumps: 25 + seed,
          ship_kills: rem(seed, 9),
          pod_kills: rem(seed, 3),
          npc_kills: 10 + rem(seed, 70),
          inserted_at: recorded_at,
          updated_at: recorded_at
        }
      end

    %{state | activities: activities}
  end

  defp seed_layout(state, now) do
    widgets =
      Layouts.core_layouts()
      |> Enum.find(&(&1.id == "core:signatures-focus"))
      |> Map.fetch!(:widgets)

    layout = %Layout{
      id: 900,
      name: "Scanning",
      owner_character_id: state.character.id,
      widgets: widgets,
      inserted_at: now,
      updated_at: now
    }

    %{state | layouts: [layout]}
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
