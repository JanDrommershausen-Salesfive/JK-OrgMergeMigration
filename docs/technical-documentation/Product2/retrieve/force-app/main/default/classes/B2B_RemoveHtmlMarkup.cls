/**
 * @description       : 
 * @author            : Sandra Salzwedel
 * @group             : 
 * @last modified on  : 10-18-2024
 * @last modified by  : Iris Parruca
**/
public class B2B_RemoveHtmlMarkup{
    
    @InvocableMethod(Label='Removes HTML markup and returns plain text')
    public static List<String> stripHtmlTags(List<String> richText) {
    
        List<String> textContent  = new List<String>(); 
        for (string s : richText) {
            textContent.add(s.stripHtmlTags());
        }
        return textContent;
    }
}