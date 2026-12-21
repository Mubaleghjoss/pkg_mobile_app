part of 'kbm_screen.dart';

String _academicText(Json target, {bool guide = true}) {
  if (!operationsEnabled) return '';
  final ref = target['reference'];
  final lines = <String>[];
  if (ref is Json && ref['status'] == 'manual') {
    final fields = {...ref}..remove('status');
    if (validReference(fields,target)) {
      lines.add('Rujukan manual • belum diverifikasi: ${displayText(ref['source'])}, '
          '${displayText(ref['context'])}, ${ref['type']} ${ref['from']}–${ref['to']}');
    }
  }
  if (guide && target['rubric_guide'] is Json) {
    lines.add('Panduan pengamatan: ${criteriaFor(target).values.join(' • ')}');
  }
  return lines.isEmpty ? '' : '\n${lines.join('\n')}';
}

class _AcademicForm extends StatefulWidget {
  const _AcademicForm({this.target, this.inventory = const []});
  final Json? target;
  final List<Json> inventory;
  @override
  State<_AcademicForm> createState() => _AcademicFormState();
}

class _AcademicFormState extends State<_AcademicForm> {
  late final previous = widget.target?['reference'];
  late final Json values = previous is Json ? ({...previous as Json}..remove('status')) : {};

  Widget field(String key, String label, int limit, {bool number = false}) => TextFormField(
    initialValue: values[key]?.toString(), maxLength: limit,
    keyboardType: number ? TextInputType.number : TextInputType.text,
    decoration: InputDecoration(label: Text(label, maxLines: 3),
      floatingLabelBehavior: FloatingLabelBehavior.always),
    onChanged: (text) => setState(() {
      values[key] = number ? (RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null)
          : key == 'name' ? roomName(text) : text.trim();
    }),
  );

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final valid = target == null ? validInventory([...widget.inventory,values]) : validReference(values,target);
    return AlertDialog(scrollable:true, insetPadding: const EdgeInsets.all(16),
      title:Text(target == null ? 'Tambah ruang' : 'Rujukan manual'),
      content:Column(mainAxisSize:MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children:[
        if (target == null) ...[
          field('name','Nama ruang yang unik',60),
          field('capacity','Kapasitas (1–1.000)',4,number:true),
        ] else ...[
          Card.filled(child: Padding(padding: const EdgeInsets.all(12), child: Text(
            'Target PPG • ${displayText(target['title'])}', style: Theme.of(context).textTheme.titleSmall))),
          const Text('Belum diverifikasi. Berlaku untuk semua bagian target. Isi sesuai sumber, jangan menebak.'),
          field('source','Judul sumber / edisi',160),
          field('context','Surat, kitab atau buku',100),
          Wrap(spacing:6, children:[for (final type in referenceTypes(target))
            ChoiceChip(label:Text(type),selected:values['type'] == type,
              onSelected:(_) => setState(() => values['type'] = type))]),
          const Text('Urut dari 1 sampai 999999. Ayat paling tinggi 286.'),
          field('from','Dari nomor',6,number:true),
          field('to','Sampai nomor',6,number:true),
        ],
      ]), actions:[
        TextButton(onPressed:() => Navigator.pop(context),child:const Text('Batal')),
        if (previous != null) TextButton(onPressed:() => Navigator.pop(context,<String,dynamic>{}),
          child:const Text('Hapus rujukan')),
        FilledButton(onPressed:valid ? () => Navigator.pop(context,values) : null,
          child:Text(target == null ? 'Tambah' : 'Buat draf baru')),
      ]);
  }
}
