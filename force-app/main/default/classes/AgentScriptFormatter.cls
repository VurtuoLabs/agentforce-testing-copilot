/**
 * Formats Agent Script content for consistent readability.
 * Normalizes line endings, indentation (2 spaces per level), and trailing whitespace.
 * Agent Script is YAML-like and whitespace-sensitive; this preserves structure while
 * ensuring consistent formatting when scripts are saved to snapshots or metadata.
 */
public with sharing class AgentScriptFormatter {

    private static final Integer INDENT_SIZE = 2;

    /**
     * Formats agent script content: normalizes line endings, indentation, and trailing whitespace.
     * @param scriptContent Raw script content (may be minified or inconsistently indented)
     * @return Formatted script with consistent 2-space indentation, or empty string if blank
     */
    public static String format(String scriptContent) {
        if (String.isBlank(scriptContent)) {
            return '';
        }
        String normalized = normalizeLineEndings(scriptContent);
        return normalizeIndentation(normalized);
    }

    /**
     * Replaces \\r\\n and \\r with \\n.
     */
    private static String normalizeLineEndings(String s) {
        if (String.isBlank(s)) return s;
        return s.replace('\r\n', '\n').replace('\r', '\n');
    }

    /**
     * Normalizes indentation to consistent 2-space levels.
     * Converts tabs to 2 spaces and rounds indent to nearest multiple of 2.
     */
    private static String normalizeIndentation(String s) {
        if (String.isBlank(s)) return s;
        String[] lines = s.split('\n');
        List<String> result = new List<String>();
        for (String line : lines) {
            result.add(normalizeLine(line));
        }
        return String.join(result, '\n');
    }

    private static String normalizeLine(String line) {
        if (line == null) return '';
        Integer indent = 0;
        Integer i = 0;
        while (i < line.length()) {
            String ch = line.substring(i, i + 1);
            if (ch == ' ') {
                indent++;
                i++;
            } else if (ch == '\t') {
                indent += INDENT_SIZE;
                i++;
            } else {
                break;
            }
        }
        String content = i < line.length() ? line.substring(i) : '';
        content = content.replaceAll('\\s+$', '');
        Integer normalizedIndent = (indent / INDENT_SIZE) * INDENT_SIZE;
        String spaces = '';
        for (Integer j = 0; j < normalizedIndent; j++) {
            spaces += ' ';
        }
        return spaces + content;
    }
}
