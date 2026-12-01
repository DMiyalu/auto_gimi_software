/// Chiffre d'affaires d'une catégorie de produits sur la période.
class CategoryRevenueItem {
  const CategoryRevenueItem({
    required this.categoryId,
    required this.label,
    required this.amount,
    required this.quantity,
    required this.percentage,
  });

  /// `null` : produits sans catégorie.
  final String? categoryId;
  final String label;
  final double amount;
  final int quantity;

  /// Part du CA total de la période, 0–100.
  final double percentage;
}
