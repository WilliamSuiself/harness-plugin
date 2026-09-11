/// 向量检索返回的笔记结果。
class RetrievedNote {
  final String entryId;
  final String title;
  final String content;
  final double score;

  const RetrievedNote({
    required this.entryId,
    required this.title,
    required this.content,
    required this.score,
  });

  String get summary => title.isEmpty ? content : '$title：$content';
}
