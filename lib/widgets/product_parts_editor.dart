import 'package:material_ui/material_ui.dart';

import '../models/erp_models.dart';

class ProductPartDraft {
  String name = '';
  String sellingPrice = '';
  String costPrice = '';
  String stockQty = '0';
  String quantityPerProduct = '1';

  ProductPartInput toInput() => ProductPartInput(
    name: name,
    sellingPrice: double.tryParse(sellingPrice.trim()) ?? double.nan,
    costPrice: double.tryParse(costPrice.trim()) ?? double.nan,
    stockQty: int.tryParse(stockQty.trim()) ?? -1,
    quantityPerProduct: int.tryParse(quantityPerProduct.trim()) ?? 0,
  );
}

class ProductPartsEditor extends StatelessWidget {
  final List<ProductPartDraft> parts;
  final VoidCallback onChanged;

  const ProductPartsEditor({
    super.key,
    required this.parts,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget field(
      String label,
      String value,
      ValueChanged<String> changed, {
      bool number = true,
    }) => SizedBox(
      width: number ? 160 : 330,
      child: TextFormField(
        initialValue: value,
        onChanged: changed,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Separate parts (${parts.length})',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text(
          'Add as many parts as needed. Quantity per product is how many of that part are included when selling one complete product. Parts can also be sold individually.',
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < parts.length; i++)
          Container(
            key: ObjectKey(parts[i]),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE4E4E7)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Part ${i + 1}')),
                    IconButton(
                      tooltip: 'Remove part',
                      onPressed: parts.length <= 1
                          ? null
                          : () {
                              parts.removeAt(i);
                              onChanged();
                            },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 14,
                  children: [
                    field(
                      'Part name *',
                      parts[i].name,
                      (v) => parts[i].name = v,
                      number: false,
                    ),
                    field(
                      'Selling price (Rs.) *',
                      parts[i].sellingPrice,
                      (v) => parts[i].sellingPrice = v,
                    ),
                    field(
                      'Cost price (Rs.) *',
                      parts[i].costPrice,
                      (v) => parts[i].costPrice = v,
                    ),
                    field(
                      'Initial stock *',
                      parts[i].stockQty,
                      (v) => parts[i].stockQty = v,
                    ),
                    field(
                      'Quantity per product *',
                      parts[i].quantityPerProduct,
                      (v) => parts[i].quantityPerProduct = v,
                    ),
                  ],
                ),
              ],
            ),
          ),
        OutlinedButton.icon(
          onPressed: () {
            parts.add(ProductPartDraft());
            onChanged();
          },
          icon: const Icon(Icons.add),
          label: const Text('Add another part'),
        ),
      ],
    );
  }
}
