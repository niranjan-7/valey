enum CountryRegion {
  india,
  unitedStates,
  unitedKingdom,
  europeanUnion,
  global;

  String get displayName {
    switch (this) {
      case CountryRegion.india:
        return 'India 🇮🇳';
      case CountryRegion.unitedStates:
        return 'United States 🇺🇸';
      case CountryRegion.unitedKingdom:
        return 'United Kingdom 🇬🇧';
      case CountryRegion.europeanUnion:
        return 'European Union 🇪🇺';
      case CountryRegion.global:
        return 'Global / Custom 🌐';
    }
  }

  String get routingCodeLabel {
    switch (this) {
      case CountryRegion.india:
        return 'IFSC Code';
      case CountryRegion.unitedStates:
        return 'Routing Number (ABA)';
      case CountryRegion.unitedKingdom:
        return 'Sort Code (6-digit)';
      case CountryRegion.europeanUnion:
        return 'BIC / SWIFT';
      case CountryRegion.global:
        return 'Bank Routing / SWIFT';
    }
  }

  String get secondaryIdentifierLabel {
    switch (this) {
      case CountryRegion.india:
        return 'UPI ID (VPA)';
      case CountryRegion.unitedStates:
        return 'ACH / Wire ID';
      case CountryRegion.unitedKingdom:
        return 'IBAN';
      case CountryRegion.europeanUnion:
        return 'IBAN';
      case CountryRegion.global:
        return 'IBAN / Local ID';
    }
  }

  String get pinLabel {
    switch (this) {
      case CountryRegion.india:
        return 'T-PIN / Transaction PIN';
      case CountryRegion.unitedStates:
        return 'Security PIN / Wire PIN';
      case CountryRegion.unitedKingdom:
        return 'Telephone Banking PIN';
      case CountryRegion.europeanUnion:
        return 'Banking PIN / TAN';
      case CountryRegion.global:
        return 'Transaction PIN';
    }
  }

  List<String> get popularBanks {
    switch (this) {
      case CountryRegion.india:
        return [
          'HDFC Bank',
          'ICICI Bank',
          'State Bank of India (SBI)',
          'Axis Bank',
          'Kotak Mahindra Bank',
          'American Express India',
          'HSBC India',
          'Standard Chartered India',
          'IndusInd Bank',
          'IDFC FIRST Bank',
        ];
      case CountryRegion.unitedStates:
        return [
          'JPMorgan Chase',
          'Bank of America',
          'Wells Fargo',
          'Citibank',
          'American Express',
          'Capital One',
          'Discover',
          'US Bank',
          'Fidelity',
        ];
      case CountryRegion.unitedKingdom:
        return [
          'Barclays',
          'HSBC UK',
          'Lloyds Bank',
          'NatWest',
          'Santander UK',
          'Monzo',
          'Revolut',
        ];
      case CountryRegion.europeanUnion:
        return [
          'BNP Paribas',
          'Deutsche Bank',
          'Santander',
          'ING Bank',
          'BBVA',
          'Intesa Sanpaolo',
          'N26',
          'Revolut EU',
        ];
      case CountryRegion.global:
        return [
          'HSBC Global',
          'Citibank Global',
          'Standard Chartered',
          'American Express',
          'Other Bank',
        ];
    }
  }
}
